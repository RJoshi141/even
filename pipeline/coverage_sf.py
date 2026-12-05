"""Measure how much of San Francisco has sidewalks mapped in OpenStreetMap.

Usage: uv run coverage_sf.py            (uses cached downloads in data/ if present)
       uv run coverage_sf.py --refresh  (download again)

For every street it checks both sides: is there a separately mapped sidewalk
running alongside, only a sidewalk tag on the street, a tag saying there's no
sidewalk, or nothing at all. Results are grouped by DataSF Analysis Neighborhood.

Writes:
  data/coverage_sf.csv   one row per neighborhood
  data/coverage_sf.html  map of every street, colored by sidewalk coverage
Read-only: doesn't touch the database.
"""
import csv
import json
import math
import sys
import time
from collections import defaultdict
from pathlib import Path

import shutil
import subprocess

import requests

from areas import AREAS

# main server first, then a public mirror when it's overloaded
OVERPASS_URLS = ["https://overpass-api.de/api/interpreter",
                 "https://overpass.private.coffee/api/interpreter",
                 "https://overpass.kumi.systems/api/interpreter"]
NEIGHBORHOOD_URLS = [
    "https://data.sfgov.org/api/geospatial/j2bu-swwd?method=export&format=GeoJSON",
    "https://data.sfgov.org/api/v3/views/j2bu-swwd/query.geojson?accessType=DOWNLOAD",
]
DATA_DIR = Path(__file__).parent / "data"
HEADERS = {"User-Agent": "even-app (https://github.com/RJoshi141/even)"}

TILES = 3            # citywide in one query times out, so split into 3x3 tiles
SAMPLE_M = 20        # check both sides of a street every 20 m
SEARCH_M = 25        # a sidewalk counts if it's within 25 m of the street centerline
MAX_ANGLE = 30       # and roughly parallel to it

STREETS = "primary|primary_link|secondary|secondary_link|tertiary|tertiary_link|trunk|trunk_link|residential|unclassified|living_street"

QUERY = """
[out:json][timeout:300];
(
  way["highway"~"^({streets})$"]({bbox});
  way["highway"="footway"]["footway"!="crossing"]({bbox});
  way["highway"="pedestrian"]({bbox});
);
out geom;
"""


# ---------- download ----------

def overpass(bbox, retries=3):
    query = QUERY.format(streets=STREETS, bbox=",".join(f"{v:.5f}" for v in bbox))
    for attempt in range(retries):
        url = OVERPASS_URLS[attempt % len(OVERPASS_URLS)]   # alternate servers between tries
        try:
            resp = requests.post(url, data={"data": query}, headers=HEADERS, timeout=360)
            if resp.status_code == 200:
                return resp.json()["elements"]
            problem = f"HTTP {resp.status_code}"
        except (requests.RequestException, ValueError) as e:   # dropped connection or half a response
            problem = type(e).__name__
        wait = 20 * (attempt + 1)
        print(f"  {url.split('/')[2]} failed ({problem}), retrying in {wait}s")
        time.sleep(wait)
    return None   # caller splits the tile into smaller pieces


def fetch_tile(bbox, depth=0):
    """Fetch a tile; if the servers keep choking on it, split it in four and fetch those."""
    elements = overpass(bbox)
    if elements is not None:
        return elements
    if depth >= 2:   # already 1/16 of a tile and still failing: the servers are down, not overloaded
        sys.exit("Overpass kept failing. Run it again in a few minutes, finished tiles are saved.")
    s, w, n, e = bbox
    lat, lon = (s + n) / 2, (w + e) / 2
    print(f"  {'  ' * depth}splitting into 4 smaller pieces...")
    out = []
    for q in ((s, w, lat, lon), (s, lon, lat, e), (lat, w, n, lon), (lat, lon, n, e)):
        out += fetch_tile(q, depth + 1)
        time.sleep(2)
    return out


PBF = DATA_DIR / "SanFrancisco.osm.pbf"   # BBBike's daily SF extract, the Overpass-free way in


def fetch_osm_pbf():
    """Read streets and sidewalks from a downloaded OSM extract instead of Overpass.
    Needs osmium-tool (brew install osmium-tool) to turn the .pbf into GeoJSON lines."""
    if not shutil.which("osmium"):
        sys.exit("Found SanFrancisco.osm.pbf but not osmium. Run: brew install osmium-tool")
    highways = DATA_DIR / "sf_highways.osm.pbf"
    seq = DATA_DIR / "sf_highways.geojsonseq"
    print("Reading the OSM extract with osmium...")
    subprocess.run(["osmium", "tags-filter", str(PBF), "w/highway", "-o", str(highways), "--overwrite"], check=True)
    subprocess.run(["osmium", "export", str(highways), "-f", "geojsonseq", "-o", str(seq), "--overwrite",
                    "--geometry-types=linestring", "--attributes=type,id"], check=True)

    keep = set(STREETS.split("|")) | {"footway", "pedestrian"}
    s, w, n, e = AREAS["sf"]
    ways = []
    # split on newlines only: splitlines() also breaks on the \x1e record separator each line starts with
    for line in seq.read_text().split("\n"):
        line = line.strip("\x1e \r")
        if not line:
            continue
        f = json.loads(line)
        props = f["properties"]
        tags = {k: v for k, v in props.items() if not k.startswith("@")}
        hw = tags.get("highway")
        if hw not in keep or (hw == "footway" and tags.get("footway") == "crossing"):
            continue
        coords = f["geometry"]["coordinates"]
        if not any(s <= lat <= n and w <= lon <= e for lon, lat in coords):
            continue                                  # the extract reaches past the city line
        ways.append({"type": "way", "id": props.get("@id"), "tags": tags,
                     "geometry": [{"lat": lat, "lon": lon} for lon, lat in coords]})
    return ways


def fetch_osm(refresh):
    out = DATA_DIR / "osm_sf_streets.json"
    if out.exists() and not refresh:
        print(f"Using cached {out.name}")
        return json.loads(out.read_text())
    if PBF.exists():
        data = fetch_osm_pbf()
        out.write_text(json.dumps(data))
        print(f"Saved {out.name}: {len(data)} ways")
        return data
    s, w, n, e = AREAS["sf"]
    ways = {}
    for i in range(TILES):
        for j in range(TILES):
            tile = (s + (n - s) * i / TILES, w + (e - w) * j / TILES,
                    s + (n - s) * (i + 1) / TILES, w + (e - w) * (j + 1) / TILES)
            num = i * TILES + j + 1
            tile_file = DATA_DIR / f"osm_sf_tile_{num}.json"   # each tile saved as it lands, so reruns resume
            if tile_file.exists() and not refresh:
                elements = json.loads(tile_file.read_text())
                print(f"Tile {num}/{TILES * TILES} cached")
            else:
                print(f"Fetching tile {num}/{TILES * TILES}...")
                elements = fetch_tile(tile)
                tile_file.write_text(json.dumps(elements))
                time.sleep(2)                    # be polite between tiles
            for el in elements:
                if el["type"] == "way" and "geometry" in el:
                    ways[el["id"]] = el          # tiles overlap at edges, dedupe by id
    data = list(ways.values())
    out.write_text(json.dumps(data))
    print(f"Saved {out.name}: {len(data)} ways")
    return data


def fetch_neighborhoods(refresh):
    out = DATA_DIR / "sf_neighborhoods.geojson"
    if out.exists() and not refresh:
        return json.loads(out.read_text())
    for url in NEIGHBORHOOD_URLS:
        try:
            resp = requests.get(url, headers=HEADERS, timeout=60)
            resp.raise_for_status()
            data = resp.json()
            if data.get("features"):
                out.write_text(json.dumps(data))
                return data
        except (requests.RequestException, ValueError):
            continue
    sys.exit("Couldn't download DataSF neighborhoods")


# ---------- geometry (local meters, good enough at city scale) ----------

LAT0, LON0 = 37.77, -122.44
KX = 111320 * math.cos(math.radians(LAT0))
KY = 110540


def xy(lat, lon):
    return ((lon - LON0) * KX, (lat - LAT0) * KY)


def seg_dist(p, a, b):
    """Distance from p to segment ab."""
    ax, ay = a
    dx, dy = b[0] - ax, b[1] - ay
    L2 = dx * dx + dy * dy or 1e-9
    t = max(0, min(1, ((p[0] - ax) * dx + (p[1] - ay) * dy) / L2))
    cx, cy = ax + t * dx, ay + t * dy
    return math.hypot(p[0] - cx, p[1] - cy)


def angle_between(u, v):
    """Smallest angle between two directions, ignoring which way they point."""
    a = abs(math.degrees(math.atan2(u[1], u[0]) - math.atan2(v[1], v[0]))) % 180
    return min(a, 180 - a)


class Grid:
    """Spatial hash of sidewalk segments so each lookup only checks nearby ones."""

    def __init__(self, cell=50):
        self.cell, self.cells = cell, defaultdict(list)

    def add(self, a, b):
        c = self.cell
        for gx in range(int(min(a[0], b[0]) // c), int(max(a[0], b[0]) // c) + 1):
            for gy in range(int(min(a[1], b[1]) // c), int(max(a[1], b[1]) // c) + 1):
                self.cells[(gx, gy)].append((a, b))

    def near(self, p, r):
        c = self.cell
        seen = set()
        for gx in range(int((p[0] - r) // c), int((p[0] + r) // c) + 1):
            for gy in range(int((p[1] - r) // c), int((p[1] + r) // c) + 1):
                for s in self.cells.get((gx, gy), ()):
                    if id(s) not in seen:
                        seen.add(id(s))
                        yield s


# ---------- neighborhoods ----------

def load_polygons(geo):
    """[(name, [rings in meters], bbox)] from the DataSF GeoJSON."""
    out = []
    for f in geo["features"]:
        props = f.get("properties") or {}
        name = next((props[k] for k in ("nhood", "nhood_name", "neighborhood", "name") if props.get(k)), None)
        name = name or next((v for v in props.values() if isinstance(v, str)), "Unknown")
        g = f["geometry"]
        polys = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
        rings = [[xy(lat, lon) for lon, lat in poly[0]] for poly in polys]  # outer rings only
        pts = [p for r in rings for p in r]
        bbox = (min(p[0] for p in pts), min(p[1] for p in pts), max(p[0] for p in pts), max(p[1] for p in pts))
        out.append((name, rings, bbox))
    return out


def in_ring(p, ring):
    x, y, inside = p[0], p[1], False
    for (x1, y1), (x2, y2) in zip(ring, ring[1:] + ring[:1]):
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
            inside = not inside
    return inside


def neighborhood_of(p, hoods, cache):
    key = (int(p[0] // 100), int(p[1] // 100))   # nearby samples share a neighborhood, cache by 100 m cell
    if key in cache:
        return cache[key]
    for name, rings, (x0, y0, x1, y1) in hoods:
        if x0 <= p[0] <= x1 and y0 <= p[1] <= y1 and any(in_ring(p, r) for r in rings):
            cache[key] = name
            return name
    cache[key] = None
    return None


# ---------- the check ----------

def side_tags(tags):
    """What the street's own tags say about each side: 'yes', 'no' or None."""
    yes = {"yes", "both", "separate", "left", "right"}
    v = tags.get("sidewalk") or tags.get("sidewalk:both")
    left = right = None
    if v in ("both", "separate", "yes"):
        left = right = "yes"
    elif v == "left":
        left, right = "yes", "no"
    elif v == "right":
        left, right = "no", "yes"
    elif v in ("no", "none"):
        left = right = "no"
    for side in ("left", "right"):
        s = tags.get(f"sidewalk:{side}")
        if s:
            val = "yes" if s in yes else "no" if s in ("no", "none") else None
            if side == "left":
                left = val or left
            else:
                right = val or right
    return left, right


def main():
    refresh = "--refresh" in sys.argv
    DATA_DIR.mkdir(exist_ok=True)
    ways = fetch_osm(refresh)
    hoods = load_polygons(fetch_neighborhoods(refresh))
    print(f"{len(hoods)} neighborhoods")

    grid = Grid()
    streets = []
    for w in ways:
        pts = [xy(g["lat"], g["lon"]) for g in w["geometry"]]
        if w["tags"].get("highway") in ("footway", "pedestrian"):
            for a, b in zip(pts, pts[1:]):
                grid.add(a, b)
        else:
            streets.append((w, pts))
    print(f"{len(streets)} street ways, checking both sides every {SAMPLE_M} m...")

    # meters of street side per neighborhood, by status
    totals = defaultdict(lambda: defaultdict(float))
    features, hood_cache = [], {}
    for w, pts in streets:
        tag_left, tag_right = side_tags(w["tags"])
        way_status = defaultdict(float)
        in_city = False
        for a, b in zip(pts, pts[1:]):
            dx, dy = b[0] - a[0], b[1] - a[1]
            L = math.hypot(dx, dy)
            if L < 1:
                continue
            n = max(1, round(L / SAMPLE_M))
            step = L / n
            for k in range(n):
                t = (k + 0.5) / n
                p = (a[0] + dx * t, a[1] + dy * t)
                found = {"left": False, "right": False}
                for s0, s1 in grid.near(p, SEARCH_M):
                    sd = (s1[0] - s0[0], s1[1] - s0[1])
                    if angle_between((dx, dy), sd) > MAX_ANGLE or seg_dist(p, s0, s1) > SEARCH_M:
                        continue
                    mid = ((s0[0] + s1[0]) / 2, (s0[1] + s1[1]) / 2)
                    cross = dx * (mid[1] - p[1]) - dy * (mid[0] - p[0])
                    found["left" if cross > 0 else "right"] = True
                hood = neighborhood_of(p, hoods, hood_cache)
                for side, tag in (("left", tag_left), ("right", tag_right)):
                    status = ("mapped" if found[side] else "tag only" if tag == "yes"
                              else "no sidewalk" if tag == "no" else "unknown")
                    way_status[status] += step
                    if hood:
                        in_city = True
                        totals[hood][status] += step
        if not in_city:
            continue   # the bounding box clips a bit of Marin, keep it off the map
        total = sum(way_status.values()) or 1
        # one color per street for the map: mostly mapped, mostly tag, mostly nothing
        worst = max(way_status, key=way_status.get) if way_status else "unknown"
        features.append({
            "type": "Feature",
            "properties": {"name": w["tags"].get("name", ""), "status": worst,
                           "mapped": round(100 * way_status["mapped"] / total)},
            "geometry": {"type": "LineString",
                         "coordinates": [[g["lon"], g["lat"]] for g in w["geometry"]]},
        })

    # ---------- report ----------
    statuses = ["mapped", "tag only", "no sidewalk", "unknown"]
    rows = []
    for hood, t in totals.items():
        total = sum(t.values()) or 1
        rows.append([hood, round(total / 1000, 1)] + [round(100 * t[s] / total) for s in statuses])
    rows.sort(key=lambda r: r[2])

    city = defaultdict(float)
    for t in totals.values():
        for s, v in t.items():
            city[s] += v
    city_total = sum(city.values()) or 1

    print(f"\n{'Neighborhood':<32}{'km':>7}{'mapped':>9}{'tag':>6}{'none':>6}{'?':>6}")
    for r in rows:
        print(f"{r[0][:31]:<32}{r[1]:>7}{r[2]:>8}%{r[3]:>5}%{r[4]:>5}%{r[5]:>5}%")
    print(f"\nAll of SF: {city_total / 1000:.0f} km of street sides, "
          + ", ".join(f"{s} {100 * city[s] / city_total:.0f}%" for s in statuses))

    with open(DATA_DIR / "coverage_sf.csv", "w", newline="") as f:
        wr = csv.writer(f)
        wr.writerow(["neighborhood", "street_side_km"] + [f"{s}_pct" for s in statuses])
        wr.writerows(rows)

    html = MAP_HTML.replace("__DATA__", json.dumps({"type": "FeatureCollection", "features": features}))
    (DATA_DIR / "coverage_sf.html").write_text(html)
    print("\nWrote data/coverage_sf.csv and data/coverage_sf.html (open it in a browser)")


MAP_HTML = """<!doctype html>
<html><head><meta charset="utf-8"><title>Even: SF sidewalk coverage</title>
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css">
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
<style>
  html,body,#map{height:100%;margin:0;font-family:Helvetica,Arial,sans-serif}
  .key{position:absolute;z-index:1000;top:12px;right:12px;background:#FBFAF7;border:2px solid #111;
       box-shadow:4px 4px 0 #111;padding:10px 12px;font-size:13px;line-height:1.7}
  .faded{filter:grayscale(1) opacity(.55)}   /* quiet basemap so the colored streets stand out */
  .key i{display:inline-block;width:18px;height:4px;margin-right:8px;vertical-align:middle}
</style></head>
<body><div id="map"></div>
<div class="key"><b>SIDEWALK COVERAGE</b><br>
  <i style="background:#15803D"></i>Mapped sidewalk<br>
  <i style="background:#D98E04"></i>Tag on street only<br>
  <i style="background:#9CA3AF"></i>Tagged no sidewalk<br>
  <i style="background:#C62828"></i>Nothing mapped</div>
<script>
const data = __DATA__;
const color = {"mapped":"#15803D","tag only":"#D98E04","no sidewalk":"#9CA3AF","unknown":"#C62828"};
const map = L.map('map').setView([37.76,-122.44], 13);
// Esri's gray canvas works from a local file; OSM's own tiles refuse requests with no website behind them
L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Base/MapServer/tile/{z}/{y}/{x}',
  {maxNativeZoom: 16, maxZoom: 19, attribution:'Tiles &copy; Esri &middot; Data &copy; OpenStreetMap contributors'}).addTo(map);
L.geoJSON(data, {
  style: f => ({color: color[f.properties.status], weight: 2.5, opacity: 0.9}),
  onEachFeature: (f, l) => l.bindTooltip(`${f.properties.name || 'Unnamed'}: ${f.properties.mapped}% mapped`)
}).addTo(map);
</script></body></html>
"""


if __name__ == "__main__":
    main()
