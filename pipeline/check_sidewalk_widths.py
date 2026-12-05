"""Can DataSF's Sidewalk Widths data fill the gaps OSM leaves?

Usage: uv run check_sidewalk_widths.py   (run coverage_sf.py first, it reuses its downloads)

For every street side OSM leaves unmapped ("unknown" or "tag only"), look for the
matching block in DataSF's Sidewalk Widths dataset (4g86-grxu) and sort it into:
  width says yes   the city recorded a sidewalk width there
  width unknown    the block is in the dataset but its width is 0 (the city's "unknown")
  no record        nothing in the dataset for that block
Read-only: doesn't touch the database.
"""
import csv
import json
import math
import sys
from collections import defaultdict

import requests

import coverage_sf as cov

WIDTH_URLS = [
    "https://data.sfgov.org/resource/4g86-grxu.geojson?$limit=50000",
    "https://data.sf.gov/api/v3/views/4g86-grxu/query.geojson?accessType=DOWNLOAD",
]
MATCH_M = 15        # centerline to centerline, so the two datasets should nearly overlap
COMPASS = {"N": 0, "NE": 45, "E": 90, "SE": 135, "S": 180, "SW": 225, "W": 270, "NW": 315}


def fetch_widths():
    out = cov.DATA_DIR / "sf_sidewalk_widths.geojson"
    if out.exists():
        return json.loads(out.read_text())
    for url in WIDTH_URLS:
        try:
            resp = requests.get(url, headers=cov.HEADERS, timeout=120)
            resp.raise_for_status()
            data = resp.json()
            if data.get("features"):
                out.write_text(json.dumps(data))
                print(f"Saved {out.name}: {len(data['features'])} blocks")
                return data
        except (requests.RequestException, ValueError):
            continue
    sys.exit("Couldn't download DataSF Sidewalk Widths")


def width_of(props):
    """Sidewalk width in feet, None when the city doesn't know. Negative means it varies, still a sidewalk."""
    try:
        w = float(props.get("sidewalk_f") or 0)
    except (TypeError, ValueError):
        return None
    return None if w == 0 else abs(w) or None


def side_matches(side, normal_bearing):
    """Does the dataset's side label (N, SE, Both...) point the same way as this street side?"""
    if not side or side.upper() == "BOTH":
        return True
    deg = COMPASS.get(side.upper())
    if deg is None:
        return True
    return abs((deg - normal_bearing + 180) % 360 - 180) <= 67.5


def main():
    path = cov.DATA_DIR / "osm_sf_streets.json"
    if not path.exists():
        sys.exit("Run coverage_sf.py first")
    ways = json.loads(path.read_text())
    hoods = cov.load_polygons(cov.fetch_neighborhoods(False))
    widths = fetch_widths()

    # index city blocks by segment, keeping width and side
    blocks = cov.Grid()
    lines = defaultdict(list)
    for f in widths["features"]:
        g = f.get("geometry") or {}
        parts = g.get("coordinates") or []
        parts = parts if g.get("type") == "MultiLineString" else [parts]
        info = (width_of(f["properties"]), f["properties"].get("side"))
        for part in parts:
            pts = [cov.xy(lat, lon) for lon, lat in part]
            for a, b in zip(pts, pts[1:]):
                blocks.add(a, b)
                lines[(a, b)].append(info)

    # rebuild the OSM sidewalk index, same as coverage_sf
    sidewalks = cov.Grid()
    streets = []
    for w in ways:
        pts = [cov.xy(g["lat"], g["lon"]) for g in w["geometry"]]
        if w["tags"].get("highway") in ("footway", "pedestrian"):
            for a, b in zip(pts, pts[1:]):
                sidewalks.add(a, b)
        else:
            streets.append((w, pts))

    totals = defaultdict(lambda: defaultdict(float))
    hood_cache = {}
    for w, pts in streets:
        tag_left, tag_right = cov.side_tags(w["tags"])
        for a, b in zip(pts, pts[1:]):
            dx, dy = b[0] - a[0], b[1] - a[1]
            L = math.hypot(dx, dy)
            if L < 1:
                continue
            n = max(1, round(L / cov.SAMPLE_M))
            step = L / n
            # compass bearing of each side's outward normal (left = rotate street direction 90° ccw)
            left_bearing = math.degrees(math.atan2(-dy, dx)) % 360    # x east, y north: bearing of (-dy, dx)
            bearings = {"left": left_bearing, "right": (left_bearing + 180) % 360}
            for k in range(n):
                t = (k + 0.5) / n
                p = (a[0] + dx * t, a[1] + dy * t)
                hood = cov.neighborhood_of(p, hoods, hood_cache)
                if not hood:
                    continue
                found = {"left": False, "right": False}
                for s0, s1 in sidewalks.near(p, cov.SEARCH_M):
                    sd = (s1[0] - s0[0], s1[1] - s0[1])
                    if cov.angle_between((dx, dy), sd) > cov.MAX_ANGLE or cov.seg_dist(p, s0, s1) > cov.SEARCH_M:
                        continue
                    mid = ((s0[0] + s1[0]) / 2, (s0[1] + s1[1]) / 2)
                    found["left" if dx * (mid[1] - p[1]) - dy * (mid[0] - p[0]) > 0 else "right"] = True
                # the city blocks running along this spot
                near = [info for s0, s1 in blocks.near(p, MATCH_M)
                        if cov.angle_between((dx, dy), (s1[0] - s0[0], s1[1] - s0[1])) <= cov.MAX_ANGLE
                        and cov.seg_dist(p, s0, s1) <= MATCH_M
                        for info in lines[(s0, s1)]]
                for side, tag in (("left", tag_left), ("right", tag_right)):
                    if found[side] or tag == "no":
                        continue          # already mapped, or OSM says there's no sidewalk
                    gap = "tag only" if tag == "yes" else "unknown"
                    mine = [wd for wd, sd in near if side_matches(sd, bearings[side])]
                    verdict = ("width says yes" if any(wd for wd in mine)
                               else "width unknown" if mine else "no record")
                    totals[hood][(gap, verdict)] += step

    verdicts = ["width says yes", "width unknown", "no record"]
    rows = []
    for hood, t in totals.items():
        unk = sum(v for (g, _), v in t.items() if g == "unknown")
        tag = sum(v for (g, _), v in t.items() if g == "tag only")
        row = [hood, round(unk / 1000, 1)]
        row += [round(100 * t[("unknown", v)] / unk) if unk else 0 for v in verdicts]
        row += [round(tag / 1000, 1), round(100 * t[("tag only", "width says yes")] / tag) if tag else 0]
        rows.append(row)
    rows.sort(key=lambda r: -r[1])

    print(f"\nBlank street sides (OSM shows nothing), what the city's data says:")
    print(f"{'Neighborhood':<32}{'blank km':>9}{'yes':>7}{'0 ft':>7}{'none':>7}   {'tag km':>7}{'yes':>7}")
    for r in rows:
        print(f"{r[0][:31]:<32}{r[1]:>9}{r[2]:>6}%{r[3]:>6}%{r[4]:>6}%   {r[5]:>7}{r[6]:>6}%")

    city = defaultdict(float)
    for t in totals.values():
        for k, v in t.items():
            city[k] += v
    unk = sum(v for (g, _), v in city.items() if g == "unknown") or 1
    tag = sum(v for (g, _), v in city.items() if g == "tag only") or 1
    print(f"\nAll of SF, blank sides ({unk / 1000:.0f} km): "
          + ", ".join(f"{v} {100 * city[('unknown', v)] / unk:.0f}%" for v in verdicts))
    print(f"All of SF, tag-only sides ({tag / 1000:.0f} km): "
          f"city width confirms {100 * city[('tag only', 'width says yes')] / tag:.0f}%")

    with open(cov.DATA_DIR / "sidewalk_widths_check.csv", "w", newline="") as f:
        wr = csv.writer(f)
        wr.writerow(["neighborhood", "blank_km", "blank_width_yes_pct", "blank_width_zero_pct",
                     "blank_no_record_pct", "tag_only_km", "tag_only_width_yes_pct"])
        wr.writerows(rows)
    print("\nWrote data/sidewalk_widths_check.csv")


if __name__ == "__main__":
    main()
