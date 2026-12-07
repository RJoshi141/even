"""Pack Muni and BART schedules into one small file the app plans trips with, offline.

Usage: uv run build_transit.py   (run export_web.py sf first, it snaps stops onto that graph)
Needs data/muni_gtfs.zip (sfmta.com/reports/gtfs-transit-data, after agreeing to the license)
and data/bart_gtfs.zip (bart.gov/dev/schedules/google_transit.zip).
Writes web/public/data/transit-sf.json and copies it into the iOS app.

What goes in:
  stops     inside SF, snapped to the nearest sidewalk node, with the sidewalk slope there
            and whether a wheelchair can board there (see ACCESSIBLE_RAIL)
  patterns  each distinct stop sequence a line runs, with the minutes between its stops and the
            times it leaves its first stop, for a weekday, a Saturday and a Sunday
  shapes    the street path each pattern follows (GTFS shapes.txt), simplified, and where on it
            each of the pattern's stops sits, so rides draw along the streets
Cable cars are left out: they can't take a wheelchair, a walker or a stroller.

Muni data: reproduced with permission granted by the City and County of San Francisco.
"""
import csv
import io
import json
import math
import re
import statistics
import sys
import zipfile
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

from areas import AREAS

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = Path(__file__).parent / "data"
GRAPH = ROOT / "web" / "public" / "data" / "graph-sf.json"
OUT = ROOT / "web" / "public" / "data" / "transit-sf.json"
SNAP_M = 80              # a stop this far from any sidewalk node is left out
SHAPE_TOL_M = 3          # simplify shapes to within this many meters
SHAPE_FAR_M = 150        # a stop further than this from its shape: draw that pattern stop to stop
KX, KY = 111320 * math.cos(math.radians(37.77)), 110540     # meters per degree around SF

# Muni's feed marks no stop as accessible, so this follows SFMTA's own list (Muni Metro Accessible
# Stops and Access on Historic Streetcars, sfmta.com, Oct 2026). Buses all kneel or have a ramp.
ACCESSIBLE_RAIL = [
    r"^Metro .* Station", r"^(Chinatown - Rose Pak|Union Square/Market St|Yerba Buena/Moscone|Forest Hill|Van Ness|West Portal) Station",
    r"^Balboa Park BART",                                                           # subway + stations
    r"^Church St & (Duboce|Market|18th|24th|30th)", r"^Duboce Ave & Church",       # J
    r"^San Jose Ave & (Randall|Geneva)",                                           # J, M
    r"St Francis Circle", r"^Junipero Serra Blvd & Ocean", r"^Ocean Ave & (Jules|Lee)",
    r"CCSF Pedestrian Bridge",                                                      # K
    r"^Taraval St & (17th|19th|22nd|30th|42nd) Ave", r"^Taraval St & Sunset", r"SF Zoo",   # L
    r"Winston/Stonestown", r"Holloway/SF State", r"^Randolph St & Arch", r"^Broad St & Plymouth",  # M
    r"^(King St & 4th|4th St & King|King St & 2nd)", r"^The Embarcadero & (Brannan|Folsom)",
    r"Duboce Park", r"^Carl St & Cole", r"^Irving St & Arguello", r"^Judah St & (9th|19th|28th) Ave",
    r"^Judah St & Sunset", r"La Playa",                                             # N
    r"^The Embarcadero & ", r"Don Chee Way",                                        # F, Embarcadero
    r"^Market St & (Van Ness|Gough|Laguna|Buchanan|Dolores|Guerrero|Church|Sanchez|Noe)",  # F, Van Ness to Castro
    r"^Market St & (7th|3rd|Main|Drumm|Kearny|Hyde|5th|1st) St",                   # F, lower Market platforms and lifts
]
ACCESSIBLE_RE = re.compile("|".join(f"(?:{p})" for p in ACCESSIBLE_RAIL))


def rows(zf, name):
    with zf.open(name) as f:
        yield from csv.DictReader(io.TextIOWrapper(f, "utf-8-sig"))


def secs(t):
    h, m, s = (int(x) for x in t.split(":"))
    return h * 3600 + m * 60 + s


def day_services(zf):
    """Regular service ids for a weekday, Saturday and Sunday (one-off holiday calendars skipped)."""
    out = {"weekday": set(), "saturday": set(), "sunday": set()}
    for c in rows(zf, "calendar.txt"):
        span = (datetime.strptime(c["end_date"], "%Y%m%d") - datetime.strptime(c["start_date"], "%Y%m%d")).days
        if span < 28:
            continue
        if c["wednesday"] == "1":
            out["weekday"].add(c["service_id"])
        if c["saturday"] == "1":
            out["saturday"].add(c["service_id"])
        if c["sunday"] == "1":
            out["sunday"].add(c["service_id"])
    return out


def simplify(pts, tol):
    """Douglas-Peucker on (x, y) meters; returns the indices kept."""
    keep = {0, len(pts) - 1}
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        far, fi = 0, None
        for i in range(a + 1, b):
            d = seg_dist(pts[i], pts[a], pts[b])
            if d > far:
                far, fi = d, i
        if fi is not None and far > tol:
            keep.add(fi)
            stack += [(a, fi), (fi, b)]
    return sorted(keep)


def seg_dist(p, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    L = dx * dx + dy * dy
    t = 0 if L == 0 else max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / L))
    return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)


def cut_shape(pts, stop_pts):
    """For each stop in order, the shape segment it sits on: searched forward from the last stop,
    stopping once a close match is well behind us, so a loop's second pass isn't taken early.
    Returns (cuts, worst distance in meters)."""
    cuts, start, worst = [], 0, 0
    for p in stop_pts:
        best, bd = start, math.inf
        for i in range(start, len(pts) - 1):
            d = seg_dist(p, pts[i], pts[i + 1])
            if d < bd:
                best, bd = i, d
            elif bd < 25 and d > bd + 200:
                break
        cuts.append(best)
        start = best
        worst = max(worst, bd)
    return cuts, worst


class Snapper:
    """Nearest main-network graph node, plus the slope of the sidewalk there."""

    def __init__(self, g):
        self.lon = [v / 1e6 for v in g["nodes"]["lon"]]
        self.lat = [v / 1e6 for v in g["nodes"]["lat"]]
        main = g["nodes"]["main"]
        self.kx = 111320 * math.cos(math.radians(37.77))
        self.cells = defaultdict(list)
        for i, m in enumerate(main):
            if m:
                self.cells[self.cell(self.lon[i], self.lat[i])].append(i)
        # steepest sidewalk touching each node, to judge whether a bus ramp lands on a hill
        E = g["edges"]
        walk_kinds = {g["kinds"].index(k) for k in ("sidewalk", "footway", "pedestrian") if k in g["kinds"]}
        self.slope = defaultdict(float)
        for s, t, k, gr in zip(E["s"], E["t"], E["kind"], E["grade"]):
            if k in walk_kinds:
                for n in (s, t):
                    self.slope[n] = max(self.slope[n], abs(gr) / 1e4)

    def cell(self, lon, lat):
        return (int(lon * self.kx // 100), int(lat * 110540 // 100))

    def snap(self, lon, lat):
        cx, cy = self.cell(lon, lat)
        best, best_d = None, SNAP_M
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for i in self.cells.get((cx + dx, cy + dy), ()):
                    d = math.hypot((self.lon[i] - lon) * self.kx, (self.lat[i] - lat) * 110540)
                    if d < best_d:
                        best, best_d = i, d
        return best, best_d


def main():
    for z in ("muni_gtfs.zip", "bart_gtfs.zip"):
        if not (DATA_DIR / z).exists():
            sys.exit(f"data/{z} missing, see the top of this file for where to download it")
    if not GRAPH.exists():
        sys.exit("web/public/data/graph-sf.json missing, run export_web.py sf first")
    snapper = Snapper(json.loads(GRAPH.read_text()))
    s_, w_, n_, e_ = AREAS["sf"]
    inside = lambda lat, lon: s_ <= lat <= n_ and w_ <= lon <= e_

    stops = []            # dicts, index = stop id in the output
    stop_index = {}       # (agency, gtfs stop_id) -> index
    routes, route_index = [], {}
    patterns = {}         # (route idx, headsign, stop tuple) -> {"times": {day: [(start, offsets)]}, "shape": key}
    shape_pts = {}        # (agency, shape_id) -> [(lon, lat)]
    dropped = defaultdict(int)

    for agency, zname in ((0, "muni_gtfs.zip"), (1, "bart_gtfs.zip")):
        zf = zipfile.ZipFile(DATA_DIR / zname)
        services = day_services(zf)
        day_of = defaultdict(list)
        for day, ids in services.items():
            for sid in ids:
                day_of[sid].append(day)

        gtfs_stops = {s["stop_id"]: s for s in rows(zf, "stops.txt")}
        pts_by_shape = defaultdict(list)
        for r in rows(zf, "shapes.txt"):
            pts_by_shape[r["shape_id"]].append((int(r["shape_pt_sequence"]), float(r["shape_pt_lon"]), float(r["shape_pt_lat"])))
        for sid, pts in pts_by_shape.items():
            shape_pts[(agency, sid)] = [(lon, lat) for _, lon, lat in sorted(pts)]
        gtfs_routes = {r["route_id"]: r for r in rows(zf, "routes.txt")}
        trips = {}
        for t in rows(zf, "trips.txt"):
            r = gtfs_routes[t["route_id"]]
            if r["route_type"] == "5" or t["service_id"] not in day_of:
                continue    # cable cars, holiday-only calendars
            trips[t["trip_id"]] = t

        def stop_idx(gid):
            key = (agency, gid)
            if key in stop_index:
                return stop_index[key]
            s = gtfs_stops[gid]
            parent = gtfs_stops.get(s.get("parent_station") or "")
            src = parent or s                                       # BART: the station, not each platform
            lat, lon = float(src["stop_lat"]), float(src["stop_lon"])
            if not inside(lat, lon):
                stop_index[key] = None
                return None
            node, dist = snapper.snap(lon, lat)
            if node is None:
                dropped["no sidewalk within 80 m"] += 1
                stop_index[key] = None
                return None
            name = re.sub(r"\s+", " ", src["stop_name"]).strip()
            stops.append({"name": name, "lat": lat, "lon": lon, "node": node, "snap": round(dist),
                          "slope": round(snapper.slope[node], 1), "agency": agency,
                          "station": (parent or {}).get("stop_id") or (s["stop_id"] if agency == 1 else None),
                          "rail_ok": agency == 1 or bool(ACCESSIBLE_RE.search(name)),
                          "code": (s.get("stop_code") or None) if agency == 0 else None})   # 511's stopcode, for live arrivals
            stop_index[key] = len(stops) - 1
            return stop_index[key]

        # stream stop_times (Muni's is ~65 MB), one trip at a time
        cur_trip, seq = None, []

        def flush():
            if cur_trip is None or cur_trip not in trips:
                return
            t = trips[cur_trip]
            r = gtfs_routes[t["route_id"]]
            path = []
            for _, gid, time in sorted(seq):
                si = stop_idx(gid)
                if si is not None and (not path or path[-1][0] != si):
                    path.append((si, time))
            if len(path) < 2:
                return
            rkey = (agency, t["route_id"])
            if rkey not in route_index:
                route_index[rkey] = len(routes)
                routes.append({"short": r["route_short_name"] or r["route_long_name"],
                               "long": r["route_long_name"].title() if agency == 0 else r["route_long_name"],
                               "type": int(r["route_type"]), "agency": agency,
                               "color": "#" + ((r.get("route_color") or "").strip() or "666666"),     # Muni pads with a space
                               "text": "#" + ((r.get("route_text_color") or "").strip() or "FFFFFF")})
            pkey = (route_index[rkey], t.get("trip_headsign", "").strip(), tuple(si for si, _ in path))
            p = patterns.setdefault(pkey, {"times": defaultdict(list), "shape": (agency, t.get("shape_id") or "")})
            start = path[0][1]
            for day in day_of[t["service_id"]]:
                p["times"][day].append((start, [tm - start for _, tm in path]))

        for st in rows(zf, "stop_times.txt"):
            if st["trip_id"] != cur_trip:
                flush()
                cur_trip, seq = st["trip_id"], []
            if cur_trip in trips:
                seq.append((int(st["stop_sequence"]), st["stop_id"], secs(st["departure_time"] or st["arrival_time"])))
        flush()
        print(f"{'Muni' if agency == 0 else 'BART'}: {sum(1 for k, v in stop_index.items() if k[0] == agency and v is not None)} stops kept")

    # SFMTA: "All stops on the T Third between Chinatown and Sunnydale are accessible"
    for (ri, _, stop_seq) in patterns:
        if routes[ri]["agency"] == 0 and routes[ri]["short"] == "T":
            for si in stop_seq:
                stops[si]["rail_ok"] = True

    # shapes: simplify each one used, then find where every pattern's stops sit on it
    simple = {}           # shape key -> [(lon, lat)], simplified
    for p in patterns.values():
        key = p["shape"]
        if key in simple or key not in shape_pts:
            continue
        raw = shape_pts[key]
        xy = [(lon * KX, lat * KY) for lon, lat in raw]
        simple[key] = [raw[i] for i in simplify(xy, SHAPE_TOL_M)] if len(raw) > 2 else raw
    cuts_of, span = {}, {}            # pattern key -> cuts; shape key -> (lo, hi) of points any pattern uses
    far = 0
    for pkey, p in patterns.items():
        key = p["shape"]
        if key not in simple:
            continue
        xy = [(lon * KX, lat * KY) for lon, lat in simple[key]]
        cuts, worst = cut_shape(xy, [(stops[si]["lon"] * KX, stops[si]["lat"] * KY) for si in pkey[2]])
        if worst > SHAPE_FAR_M:
            far += 1
            continue
        cuts_of[pkey] = cuts
        lo, hi = span.get(key, (cuts[0], cuts[-1] + 1))
        span[key] = (min(lo, cuts[0]), max(hi, cuts[-1] + 1))
    # keep only the stretch inside SF that patterns use, one copy per shape
    shape_index, shape_n, shape_g = {}, [], []
    px = py = 0
    for key, (lo, hi) in span.items():
        shape_index[key] = len(shape_n)
        part = simple[key][lo:hi + 1]
        shape_n.append(len(part))
        for lon, lat in part:
            x, y = round(lon * 1e6), round(lat * 1e6)
            shape_g += [x - px, y - py]
            px, py = x, y

    # columnar output, offsets as the median minutes-from-first-stop across a pattern's trips
    out_patterns = []
    for pkey, p in patterns.items():
        ri, headsign, stop_seq = pkey
        all_offsets = [offs for trips_ in p["times"].values() for _, offs in trips_]
        offsets = [round(statistics.median(col)) for col in zip(*all_offsets)]
        shaped = pkey in cuts_of
        out_patterns.append({
            "route": ri, "headsign": headsign, "stops": list(stop_seq), "offsets": offsets,
            "shape": shape_index[p["shape"]] if shaped else -1,
            "cuts": [c - span[p["shape"]][0] for c in cuts_of[pkey]] if shaped else [],
            **{day: sorted(start for start, _ in p["times"].get(day, [])) for day in ("weekday", "saturday", "sunday")},
        })

    out = {
        "version": 1,
        "generated": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "notice": "Muni data reproduced with permission granted by the City and County of San Francisco. BART schedule data from bart.gov.",
        "stops": {k: [s[k] for s in stops] for k in ("name", "lat", "lon", "node", "snap", "slope", "agency", "station", "rail_ok", "code")},
        "routes": {k: [r[k] for r in routes] for k in ("short", "long", "type", "agency", "color", "text")},
        "patterns": out_patterns,
        # shape i's points are g[2*sum(n[:i]) ...], [lon, lat] * 1e6, delta encoded across the whole list
        "shapes": {"n": shape_n, "g": shape_g},
    }
    OUT.write_text(json.dumps(out, separators=(",", ":")))
    rail = [s for s in stops if s["agency"] == 0]
    print(f"Wrote {OUT.relative_to(ROOT)}: {len(stops)} stops, {len(routes)} routes, "
          f"{len(out_patterns)} patterns, {OUT.stat().st_size / 1e6:.1f} MB")
    print(f"Stops on steep sidewalk (over 8%): {sum(1 for s in stops if s['slope'] > 8)}")
    print(f"Shapes: {len(shape_n)}, {sum(shape_n)} points; {len(cuts_of)} of {len(patterns)} patterns follow one, "
          f"{far} drawn stop to stop (a stop over {SHAPE_FAR_M} m off its shape)")
    for why, n in dropped.items():
        print(f"Left out, {why}: {n}")
    ios = ROOT / "ios" / "Even" / "Even" / "Data"
    if ios.is_dir():
        (ios / OUT.name).write_bytes(OUT.read_bytes())
        print(f"Copied to {(ios / OUT.name).relative_to(ROOT)}")


if __name__ == "__main__":
    main()
