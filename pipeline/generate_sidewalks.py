"""Fill the sidewalks OSM is missing, so Even can route across all of San Francisco.

Usage: uv run generate_sidewalks.py [area]   (default: sf, run extract_osm.py first)

For every block face (one side of a street between two intersections) with no
mapped sidewalk, decide from the evidence, strongest first:
  city       DataSF Sidewalk Widths records a sidewalk there
  osm_tag    the street is tagged sidewalk=both/left/right in OSM
  estimated  a residential street with no data either way (SF residential
             streets almost always have sidewalks); never in parks, the
             Presidio or Treasure Island
Then draws the sidewalk parallel to the street, joins the corners, and adds a
crosswalk across each street at intersections that don't have one mapped.

Every generated way gets a negative id and an even:source tag, so routing can
prefer real data and the app can say when a block is estimated.

Writes data/generated_<area>.json (load_osm.py merges it in) and
data/generated_<area>.html (map preview). Doesn't touch the database.
"""
import json
import math
import statistics
import sys
from collections import Counter, defaultdict

import check_sidewalk_widths as widths_check
import coverage_sf as cov

STREET_HW = set(cov.STREETS.split("|"))
ESTIMATE_HW = {"residential", "living_street"}   # unclassified in SF is often industrial, don't guess there
NO_ESTIMATE_HOODS = {"Presidio", "Golden Gate Park", "Treasure Island", "Lincoln Park", "McLaren Park"}
CONFIDENCE = {"city": 0, "osm_tag": 1, "estimated": 2}   # lower is stronger evidence

DEFAULT_SIDEWALK_M = 2.4       # ~8 ft, typical SF residential sidewalk when the city has no width
CORNER_SNAP_M = 12             # how far from the expected corner a mapped sidewalk can be and still join
EXISTING_CROSSING_M = 8        # a mapped crosswalk this close to where ours would go means skip ours
MEDIAN_M = 30                  # a parallel street this close on one side means that side faces a median
GAP_M = 20                     # a loose sidewalk end joins the nearest walkway this close, unless that crosses a street


# ---------- small geometry helpers, all in local meters (see coverage_sf) ----------

def lonlat(p):
    return (round(p[0] / cov.KX + cov.LON0, 7), round(p[1] / cov.KY + cov.LAT0, 7))


def unit(dx, dy):
    L = math.hypot(dx, dy) or 1e-9
    return dx / L, dy / L


def length(pts):
    return sum(math.dist(a, b) for a, b in zip(pts, pts[1:]))


def offset_line(pts, d):
    """Parallel copy of a polyline, d meters to the left (negative = right). Mitered corners."""
    normals = []
    for a, b in zip(pts, pts[1:]):
        ux, uy = unit(b[0] - a[0], b[1] - a[1])
        normals.append((-uy, ux))
    out = []
    for i, p in enumerate(pts):
        if i == 0:
            m = normals[0]
        elif i == len(pts) - 1:
            m = normals[-1]
        else:
            m = unit(normals[i - 1][0] + normals[i][0], normals[i - 1][1] + normals[i][1])
        # miter: push corners out further so the offset stays parallel, capped on sharp bends
        cos_half = max(0.5, m[0] * normals[min(i, len(normals) - 1)][0] + m[1] * normals[min(i, len(normals) - 1)][1])
        out.append((p[0] + m[0] * d / cos_half, p[1] + m[1] * d / cos_half))
    return out


def trim(pts, start, end):
    """Cut `start` meters off the front and `end` meters off the back of a polyline."""
    def cut_front(pts, dist):
        if dist <= 0:
            return pts
        for i, (a, b) in enumerate(zip(pts, pts[1:])):
            seg = math.dist(a, b)
            if dist < seg:
                t = dist / seg
                return [(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)] + pts[i + 1:]
            dist -= seg
        return []
    pts = cut_front(pts, start)
    pts = cut_front(pts[::-1], end)[::-1] if pts else []
    return pts


def road_half_width(tags):
    """Centerline to curb, in meters. From lanes when tagged, otherwise a typical SF street of that class."""
    try:
        lanes = int(str(tags.get("lanes", "")).split(";")[0])
    except ValueError:
        lanes = 0
    if lanes:
        return lanes * 3.3 / 2 + 2.4          # plus a parking lane
    return {"primary": 9.5, "primary_link": 5.0, "trunk": 10.0, "trunk_link": 5.0,
            "secondary": 8.5, "secondary_link": 5.0, "tertiary": 7.5, "tertiary_link": 5.0,
            "residential": 6.0, "living_street": 4.0, "unclassified": 6.0}.get(tags.get("highway"), 6.0)


# ---------- street network: block faces between intersections ----------

def street_chains(street_ways):
    """Split the street network into chains of vertices between intersections and dead ends."""
    key = lambda g: (round(g["lon"], 7), round(g["lat"], 7))
    xy, adj = {}, defaultdict(dict)        # adj[v][w] = (way index, +1 if the way runs v -> w, else -1)
    for wi, w in enumerate(street_ways):
        ks = [key(g) for g in w["geometry"]]
        for g, k in zip(w["geometry"], ks):
            xy[k] = cov.xy(g["lat"], g["lon"])
        for a, b in zip(ks, ks[1:]):
            if a != b:
                adj[a][b] = (wi, 1)
                adj[b][a] = (wi, -1)
    degree = {v: len(n) for v, n in adj.items()}

    chains, seen = [], set()
    for start in adj:
        if degree[start] == 2:
            continue
        for nxt in adj[start]:
            if (start, nxt) in seen:
                continue
            verts, wis, prev, cur = [start], [], start, nxt
            seen.add((start, nxt))
            wis.append(adj[start][nxt])
            while degree[cur] == 2 and cur != start:
                verts.append(cur)
                a, b = list(adj[cur])
                step = b if a == prev else a
                seen.add((cur, step))
                wis.append(adj[cur][step])
                prev, cur = cur, step
            verts.append(cur)
            seen.add((cur, prev))   # walking back from the far end is the same chain
            chains.append({"verts": verts, "ways": wis, "pts": [xy[v] for v in verts]})
    return chains, degree, xy


# ---------- evidence per block face ----------

class Evidence:
    def __init__(self, elements, widths_geo, hoods):
        self.hoods, self.hood_cache = hoods, {}
        self.sidewalks, self.crossings = cov.Grid(), cov.Grid()
        self.seg_owner = {}     # mapped sidewalk segment -> (way id, segment index, lon/lat of both ends)
        self.streets = cov.Grid()
        self.street_way = {}

        for e in elements:
            if e["type"] != "way":
                continue
            hw, pts = e["tags"].get("highway"), [cov.xy(g["lat"], g["lon"]) for g in e["geometry"]]
            if hw in STREET_HW:
                for a, b in zip(pts, pts[1:]):
                    self.streets.add(a, b)
                    self.street_way[(a, b)] = e["id"]
                continue
            if hw not in ("footway", "pedestrian"):
                continue
            is_crossing = e["tags"].get("footway") == "crossing"
            for i, (a, b) in enumerate(zip(pts, pts[1:])):
                (self.crossings if is_crossing else self.sidewalks).add(a, b)
                if not is_crossing:
                    ga, gb = e["geometry"][i], e["geometry"][i + 1]
                    self.seg_owner[(a, b)] = (e["id"], i, (ga["lon"], ga["lat"]), (gb["lon"], gb["lat"]))

        self.blocks, self.block_info = cov.Grid(), defaultdict(list)
        for f in widths_geo["features"]:
            g = f.get("geometry") or {}
            parts = g.get("coordinates") or []
            parts = parts if g.get("type") == "MultiLineString" else [parts]
            info = (widths_check.width_of(f["properties"]), f["properties"].get("side"))
            for part in parts:
                pts = [cov.xy(lat, lon) for lon, lat in part]
                for a, b in zip(pts, pts[1:]):
                    self.blocks.add(a, b)
                    self.block_info[(a, b)].append(info)

    def side_of(self, p, d, q):
        """+1 if q is left of direction d at p, -1 if right."""
        return 1 if d[0] * (q[1] - p[1]) - d[1] * (q[0] - p[0]) > 0 else -1

    def osm_sidewalk(self, p, d, sign):
        for s0, s1 in self.sidewalks.near(p, cov.SEARCH_M):
            if (cov.angle_between(d, (s1[0] - s0[0], s1[1] - s0[1])) <= cov.MAX_ANGLE
                    and cov.seg_dist(p, s0, s1) <= cov.SEARCH_M
                    and self.side_of(p, d, ((s0[0] + s1[0]) / 2, (s0[1] + s1[1]) / 2)) == sign):
                return True
        return False

    def median(self, p, d, sign, way_id):
        """Another street running parallel just off this side: the inner side of a divided road."""
        for s0, s1 in self.streets.near(p, MEDIAN_M):
            if self.street_way.get((s0, s1)) == way_id:
                continue
            if cov.angle_between(d, (s1[0] - s0[0], s1[1] - s0[1])) > 20 or cov.seg_dist(p, s0, s1) > MEDIAN_M:
                continue
            mid = ((s0[0] + s1[0]) / 2, (s0[1] + s1[1]) / 2)
            perp = abs(d[0] * (mid[1] - p[1]) - d[1] * (mid[0] - p[0]))   # d is unit, so this is meters off-axis
            if perp > 5 and self.side_of(p, d, mid) == sign:
                return True
        return False

    def city_width(self, p, d, sign):
        """Sidewalk width in feet if the city recorded one on this side, 0 if it knows the block but not the width."""
        bearing = math.degrees(math.atan2(-d[1] * sign, d[0] * sign)) % 360   # compass of this side's outward normal
        best = None
        for s0, s1 in self.blocks.near(p, widths_check.MATCH_M):
            if (cov.angle_between(d, (s1[0] - s0[0], s1[1] - s0[1])) > cov.MAX_ANGLE
                    or cov.seg_dist(p, s0, s1) > widths_check.MATCH_M):
                continue
            for w, side in self.block_info[(s0, s1)]:
                if widths_check.side_matches(side, bearing):
                    best = max(best or 0, w or 0)
        return best

    def hood(self, p):
        return cov.neighborhood_of(p, self.hoods, self.hood_cache)


def decide(chain, ways, ev, sign):
    """What this side of the block gets: (source or None, city width in ft or None)."""
    votes, wds = defaultdict(float), []
    pts = chain["pts"]
    for (a, b), (wi, way_dir) in zip(zip(pts, pts[1:]), chain["ways"]):
        tags = ways[wi]["tags"]
        L = math.dist(a, b)
        if L < 1:
            continue
        d = unit(b[0] - a[0], b[1] - a[1])
        # OSM's sidewalk:left/right follow the way's direction, which may run against the chain
        tag = cov.side_tags(tags)[0 if sign * way_dir > 0 else 1]
        blocked = (tags.get("bridge") or tags.get("tunnel") or tags.get("foot") == "no"
                   or tags.get("motorroad") == "yes")
        n = max(1, round(L / cov.SAMPLE_M))
        for k in range(n):
            t = (k + 0.5) / n
            p = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
            step = L / n
            hood = ev.hood(p)
            if blocked or not hood:
                votes[None] += step
            elif ev.osm_sidewalk(p, d, sign):
                votes["osm"] += step
            elif tag == "no" or ev.median(p, d, sign, ways[wi]["id"]):
                votes[None] += step
            else:
                wd = ev.city_width(p, d, sign)
                if wd:
                    votes["city"] += step
                    wds.append(wd)
                elif tag == "yes":
                    votes["osm_tag"] += step
                elif tags.get("highway") in ESTIMATE_HW and hood not in NO_ESTIMATE_HOODS:
                    votes["estimated"] += step
                else:
                    votes[None] += step
    if not votes:
        return None, None
    winner = max(votes, key=votes.get)
    if winner in (None, "osm"):
        return None, None
    # tag-only and city evidence on the same block: city wins, it's a survey
    if winner == "osm_tag" and votes["city"] > 0:
        winner = "city"
    return winner, (statistics.median(wds) if wds else None)


# ---------- build ----------

def main():
    area = sys.argv[1] if len(sys.argv) > 1 else "sf"
    src = cov.DATA_DIR / f"osm_{area}.json"
    if not src.exists():
        sys.exit(f"{src.name} not found, run extract_osm.py {area} first")
    elements = json.loads(src.read_text())["elements"]
    hoods = cov.load_polygons(cov.fetch_neighborhoods(False))
    ev = Evidence(elements, widths_check.fetch_widths(), hoods)

    street_ways = [e for e in elements if e["type"] == "way" and e["tags"].get("highway") in STREET_HW]
    chains, degree, vxy = street_chains(street_ways)
    print(f"{len(street_ways)} streets, {len(chains)} block faces between intersections")

    # half width per chain, then how far back from each intersection sidewalks stop
    for c in chains:
        wis = [wi for wi, _ in c["ways"]]
        tags = street_ways[max(set(wis), key=wis.count)]["tags"]
        c["half"] = road_half_width(tags)
    node_trim = defaultdict(float)
    for c in chains:
        for v in (c["verts"][0], c["verts"][-1]):
            node_trim[v] = max(node_trim[v], c["half"] + 1.5)

    new_ways, next_id = [], -1
    splits = defaultdict(list)    # OSM way id -> points to insert so our corners attach mid-sidewalk
    stubs = {}            # (chain index, which end, side sign) -> (meters xy, exact lon/lat, source)
    km = Counter()

    def add_way(coords_ll, tags):
        nonlocal next_id
        new_ways.append({"type": "way", "id": next_id, "tags": tags,
                         "geometry": [{"lat": lat, "lon": lon} for lon, lat in coords_ll]})
        next_id -= 1

    for ci, c in enumerate(chains):
        if length(c["pts"]) < 4:
            continue
        for sign in (1, -1):
            source, width_ft = decide(c, street_ways, ev, sign)
            if not source:
                continue
            sw_m = min(6.0, max(1.5, width_ft * 0.3048)) if width_ft else DEFAULT_SIDEWALK_M
            line = offset_line(c["pts"], sign * (c["half"] + sw_m / 2))
            v0, v1 = c["verts"][0], c["verts"][-1]
            line = trim(line, node_trim[v0] if degree[v0] >= 3 else 0, node_trim[v1] if degree[v1] >= 3 else 0)
            # shorter is junction geometry, not a real block (and estimates need a bit more to be worth it)
            if len(line) < 2 or length(line) < (25 if source == "estimated" else 15):
                continue
            ll = [lonlat(p) for p in line]
            tags = {"highway": "footway", "footway": "sidewalk", "even:source": source}
            if width_ft:
                tags["width"] = f"{width_ft * 0.3048:.1f}"
            add_way(ll, tags)
            km[source] += length(line) / 1000
            stubs[(ci, 0, sign)] = (line[0], ll[0], source)
            stubs[(ci, 1, sign)] = (line[-1], ll[-1], source)
    print("Sidewalks: " + ", ".join(f"{k} {v:.0f} km" for k, v in km.items()))

    # ---------- corners and crosswalks at each intersection ----------
    legs = defaultdict(list)    # intersection -> [(angle, chain index, which end, unit dir away from it)]
    for ci, c in enumerate(chains):
        for end, (v, nxt) in ((0, (c["pts"][0], c["pts"][1])), (1, (c["pts"][-1], c["pts"][-2]))):
            node = c["verts"][0] if end == 0 else c["verts"][-1]
            if degree[node] >= 3:
                d = unit(nxt[0] - v[0], nxt[1] - v[1])
                legs[node].append((math.atan2(d[1], d[0]), ci, end, d))

    def anchor(node, ci, end, out_sign, d):
        """Where a corner or crosswalk attaches on one side of a leg: our sidewalk's end, or a mapped one nearby."""
        chain_sign = out_sign if end == 0 else -out_sign   # chain's own left/right flips when walking it backwards
        stub = stubs.get((ci, end, chain_sign))
        if stub:
            return stub[1], stub[2]
        p0 = vxy[node]
        T, off = node_trim[node], chains[ci]["half"] + DEFAULT_SIDEWALK_M / 2
        nx, ny = -d[1] * out_sign, d[0] * out_sign
        want = (p0[0] + d[0] * T + nx * off, p0[1] + d[1] * T + ny * off)
        best, best_d = None, CORNER_SNAP_M
        for s0, s1 in ev.sidewalks.near(want, CORNER_SNAP_M):
            dist = cov.seg_dist(want, s0, s1)
            if dist < best_d and (s0, s1) in ev.seg_owner:
                best, best_d = (s0, s1), dist
        if not best:
            return None, None
        return snap_onto(best, want), "osm"

    def snap_onto(seg, want):
        """Closest spot on a mapped sidewalk. Mid-segment spots become a new vertex on that OSM way,
        since the graph only joins ways at shared vertices."""
        (s0, s1), (way_id, idx, ll0, ll1) = seg, ev.seg_owner[seg]
        dx, dy = s1[0] - s0[0], s1[1] - s0[1]
        t = max(0.0, min(1.0, ((want[0] - s0[0]) * dx + (want[1] - s0[1]) * dy) / ((dx * dx + dy * dy) or 1e-9)))
        seg_len = math.hypot(dx, dy)
        if t * seg_len < 1.0:
            return (round(ll0[0], 7), round(ll0[1], 7))
        if (1 - t) * seg_len < 1.0:
            return (round(ll1[0], 7), round(ll1[1], 7))
        pt = (round(ll0[0] + (ll1[0] - ll0[0]) * t, 7), round(ll0[1] + (ll1[1] - ll0[1]) * t, 7))
        splits[way_id].append((idx, t, pt[0], pt[1]))
        return pt

    def weakest(*sources):
        return max((s for s in sources if s in CONFIDENCE), key=CONFIDENCE.get)

    corners = crossings = 0
    for node, ls in legs.items():
        ls.sort()
        for i, (ang, ci, end, d) in enumerate(ls):
            # corner between this leg's left side and the next leg's (counterclockwise) right side
            _, cj, end_j, dj = ls[(i + 1) % len(ls)]
            if len(ls) > 1:
                a, sa = anchor(node, ci, end, 1, d)
                b, sb = anchor(node, cj, end_j, -1, dj)
                if a and b and a != b and (sa in CONFIDENCE or sb in CONFIDENCE):
                    pa, pb = cov.xy(a[1], a[0]), cov.xy(b[1], b[0])
                    if math.dist(pa, pb) < 40:
                        add_way([a, b], {"highway": "footway", "footway": "sidewalk", "even:source": weakest(sa, sb)})
                        corners += 1
            # crosswalk across this leg
            left, sl = anchor(node, ci, end, 1, d)
            right, sr = anchor(node, ci, end, -1, d)
            if not (left and right) or not (sl in CONFIDENCE or sr in CONFIDENCE):
                continue
            tags = street_ways[chains[ci]["ways"][0 if end == 0 else -1][0]]["tags"]
            if tags.get("bridge") or tags.get("tunnel"):
                continue
            p0, T = vxy[node], node_trim[node]
            q = (p0[0] + d[0] * T, p0[1] + d[1] * T)
            if any(cov.seg_dist(q, s0, s1) < EXISTING_CROSSING_M
                   and cov.angle_between(d, (s1[0] - s0[0], s1[1] - s0[1])) > 45
                   for s0, s1 in ev.crossings.near(q, EXISTING_CROSSING_M)):
                continue    # OSM already has a crosswalk here
            add_way([left, right], {"highway": "footway", "footway": "crossing", "crossing": "unmarked",
                                    "even:source": weakest(sl, sr)})
            crossings += 1
    print(f"Corners joined: {corners}, crosswalks added: {crossings}")
    print(f"Loose ends joined: {close_gaps(new_ways, elements, ev, splits, add_way)}")

    out = cov.DATA_DIR / f"generated_{area}.json"
    out.write_text(json.dumps({"elements": new_ways, "splits": {str(k): v for k, v in splits.items()}}))
    print(f"Attached to {sum(len(v) for v in splits.values())} spots along {len(splits)} mapped sidewalks")
    write_preview(area, elements, new_ways)
    print(f"Wrote {out.name} ({len(new_ways)} ways) and generated_{area}.html")


def segments_cross(p1, p2, q1, q2):
    """True if segment p1-p2 properly crosses q1-q2."""
    def orient(a, b, c):
        v = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
        return (v > 1e-9) - (v < -1e-9)
    return (orient(p1, p2, q1) != orient(p1, p2, q2) and orient(q1, q2, p1) != orient(q1, q2, p2)
            and 0 not in (orient(p1, p2, q1), orient(p1, p2, q2)))


def close_gaps(new_ways, elements, ev, splits, add_way):
    """Join generated sidewalk ends that touch nothing to the nearest walkway, without cutting across a street."""
    key = lambda g: (round(g["lon"], 7), round(g["lat"], 7))
    uses = Counter()
    ped = [e for e in elements if e["type"] == "way" and e["tags"].get("highway") not in STREET_HW] + new_ways
    for w in ped:
        for g in w["geometry"]:
            uses[key(g)] += 1
    for pts in splits.values():
        for _, _, lon, lat in pts:
            uses[(lon, lat)] += 1

    # everything walkable we could attach to: mapped sidewalks (seg_owner) plus our own sidewalks
    targets, owner = cov.Grid(), {}
    for seg, info in ev.seg_owner.items():
        targets.add(*seg)
        owner[seg] = ("osm",) + info
    for w in new_ways:
        if w["tags"].get("footway") != "sidewalk":
            continue
        gs = w["geometry"]
        for i, (ga, gb) in enumerate(zip(gs, gs[1:])):
            seg = (cov.xy(ga["lat"], ga["lon"]), cov.xy(gb["lat"], gb["lon"]))
            targets.add(*seg)
            owner[seg] = ("gen", w, i, (ga["lon"], ga["lat"]), (gb["lon"], gb["lat"]))

    inserts, joined = defaultdict(list), 0      # generated way id -> points to add, applied at the end
    for w in list(new_ways):
        if w["tags"].get("footway") != "sidewalk" or len(w["geometry"]) < 2:
            continue
        for g in (w["geometry"][0], w["geometry"][-1]):
            if uses[key(g)] > 1:
                continue        # already touches something
            p = cov.xy(g["lat"], g["lon"])
            best, best_d = None, GAP_M
            for seg in targets.near(p, GAP_M):
                info = owner.get(seg)
                if not info or (info[0] == "gen" and info[1] is w):
                    continue
                d = cov.seg_dist(p, *seg)
                if d < best_d:
                    best, best_d = seg, d
            if not best:
                continue
            (s0, s1), info = best, owner[best]
            dx, dy = s1[0] - s0[0], s1[1] - s0[1]
            t = max(0.0, min(1.0, ((p[0] - s0[0]) * dx + (p[1] - s0[1]) * dy) / ((dx * dx + dy * dy) or 1e-9)))
            q = (s0[0] + dx * t, s0[1] + dy * t)
            if any(segments_cross(p, q, a, b) for a, b in ev.streets.near(((p[0] + q[0]) / 2, (p[1] + q[1]) / 2), GAP_M)):
                continue        # that would be a crosswalk nobody surveyed
            ll0, ll1 = info[-2], info[-1]
            if t * math.hypot(dx, dy) < 1.0:
                pt = (round(ll0[0], 7), round(ll0[1], 7))
            elif (1 - t) * math.hypot(dx, dy) < 1.0:
                pt = (round(ll1[0], 7), round(ll1[1], 7))
            else:
                pt = (round(ll0[0] + (ll1[0] - ll0[0]) * t, 7), round(ll0[1] + (ll1[1] - ll0[1]) * t, 7))
                if info[0] == "osm":
                    splits[info[1]].append((info[2], t, pt[0], pt[1]))
                else:
                    inserts[id(info[1])].append((info[1], info[2], t, pt))
            add_way([key(g), pt], {"highway": "footway", "footway": "sidewalk", "even:source": w["tags"]["even:source"]})
            uses[key(g)] += 1
            uses[pt] += 1
            joined += 1

    # add the new vertices to our own sidewalks, back to front so indexes stay valid
    for items in inserts.values():
        way = items[0][0]
        for _, idx, _, (lon, lat) in sorted(items, key=lambda it: (it[1], it[2]), reverse=True):
            way["geometry"].insert(idx + 1, {"lat": lat, "lon": lon})
    return joined


def write_preview(area, elements, new_ways):
    feats = []
    for e in elements:
        if e["type"] == "way" and e["tags"].get("highway") in ("footway", "pedestrian"):
            feats.append({"type": "Feature", "properties": {"s": "osm"},
                          "geometry": {"type": "LineString", "coordinates": [[g["lon"], g["lat"]] for g in e["geometry"]]}})
    for e in new_ways:
        s = e["tags"]["even:source"] + ("-x" if e["tags"].get("footway") == "crossing" else "")
        feats.append({"type": "Feature", "properties": {"s": s},
                      "geometry": {"type": "LineString", "coordinates": [[g["lon"], g["lat"]] for g in e["geometry"]]}})
    html = PREVIEW.replace("__DATA__", json.dumps({"type": "FeatureCollection", "features": feats}))
    (cov.DATA_DIR / f"generated_{area}.html").write_text(html)


PREVIEW = """<!doctype html>
<html><head><meta charset="utf-8"><title>Even: generated sidewalks</title>
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css">
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
<style>
  html,body,#map{height:100%;margin:0;font-family:Helvetica,Arial,sans-serif}
  .faded{filter:grayscale(1) opacity(.5)}
  .key{position:absolute;z-index:1000;top:12px;right:12px;background:#FBFAF7;border:2px solid #111;
       box-shadow:4px 4px 0 #111;padding:10px 12px;font-size:13px;line-height:1.7}
  .key i{display:inline-block;width:18px;height:4px;margin-right:8px;vertical-align:middle}
</style></head>
<body><div id="map"></div>
<div class="key"><b>SIDEWALKS</b><br>
  <i style="background:#9CA3AF"></i>Mapped in OSM<br>
  <i style="background:#1D4ED8"></i>Added: city width data<br>
  <i style="background:#D98E04"></i>Added: OSM street tag<br>
  <i style="background:#C62828"></i>Added: estimated<br>
  <i style="background:#111;height:2px"></i>Added crosswalk</div>
<script>
const data = __DATA__;
const color = s => s.endsWith('-x') ? '#111' : ({osm:'#9CA3AF', city:'#1D4ED8', osm_tag:'#D98E04', estimated:'#C62828'})[s];
const map = L.map('map', {preferCanvas: true}).setView([37.735,-122.415], 15);
// Esri's gray canvas works from a local file; OSM's own tiles refuse requests with no website behind them
L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Base/MapServer/tile/{z}/{y}/{x}',
  {maxNativeZoom: 16, maxZoom: 19, attribution:'Tiles &copy; Esri &middot; Data &copy; OpenStreetMap contributors'}).addTo(map);
L.geoJSON(data, {style: f => ({color: color(f.properties.s), weight: f.properties.s.endsWith('-x') ? 1.5 : 2.5,
  opacity: 0.9, dashArray: f.properties.s.endsWith('-x') ? '3 3' : null})}).addTo(map);
</script></body></html>
"""


if __name__ == "__main__":
    main()
