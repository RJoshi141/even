"""Export the routable graph as one static file for the web app, which routes in the browser.

Usage: uv run export_web.py [area]   (default: sf-core)
Needs build_graph.py to have run. Writes web/public/data/graph-<area>.json

Columnar and integer-packed so it stays small once gzipped:
  coordinates  x 1e6 (same precision as the API's GeoJSON)
  grade        x 1e4, percent, source -> target
  length       x 100, meters
  geometry     one flat list of [lon, lat] deltas, gn[i] points per edge
"""
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

import psycopg
from dotenv import load_dotenv

from areas import AREAS

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "web" / "public" / "data"

KINDS = ["sidewalk", "crossing", "footway", "pedestrian", "steps", "elevator"]
CURBS = ["ramp", "flush", "barrier", "unknown"]
SIDES = ["north", "east", "south", "west"]   # which side of its street a sidewalk runs on

EDGES_SQL = """
SELECT e.source, e.target, e.osm_id, e.kind, e.length_m, e.grade, e.curb,
       e.steep_ramp, e.poor_ramp, w.tags->>'surface', w.tags->>'name',
       ST_AsGeoJSON(e.geom, 6), e.origin, e.street, e.side
FROM edges e JOIN osm_ways w ON w.osm_id = e.osm_id
ORDER BY e.id
"""


def table():
    """String table: value -> index, None -> -1."""
    values: list[str] = []
    index: dict[str, int] = {}

    def code(v):
        if v is None:
            return -1
        if v not in index:
            index[v] = len(values)
            values.append(v)
        return index[v]
    return values, code


def main():
    area = sys.argv[1] if len(sys.argv) > 1 else "sf-core"
    load_dotenv(ROOT / ".env")
    db_url = os.environ.get("DATABASE_URL") or sys.exit("DATABASE_URL missing, copy .env.example to .env")

    with psycopg.connect(db_url) as conn, conn.cursor() as cur:
        cur.execute("SELECT id, in_main, ST_X(geom), ST_Y(geom) FROM nodes ORDER BY id")
        node_rows = cur.fetchall()
        cur.execute(EDGES_SQL)
        edge_rows = cur.fetchall()

    if not edge_rows:
        sys.exit("No edges found, run build_graph.py first")

    # node ids become array positions
    idx = {nid: i for i, (nid, *_) in enumerate(node_rows)}
    nodes = {
        "lon": [round(x * 1e6) for _, _, x, _ in node_rows],
        "lat": [round(y * 1e6) for _, _, _, y in node_rows],
        "main": [1 if m else 0 for _, m, _, _ in node_rows],
    }

    surfaces, surface_code = table()
    names, name_code = table()
    osm_ids, osm_code = table()   # crossings are counted once per OSM way
    streets, street_code = table()   # name_edges.py: the street alongside, or the street a crosswalk crosses
    cols = {k: [] for k in ["s", "t", "osm", "kind", "len", "grade", "curb", "flags", "surface", "name",
                            "street", "side", "gn", "g"]}
    px = py = 0
    for s, t, osm_id, kind, length, grade, curb, steep, poor, surface, name, gj, origin, street, side in edge_rows:
        cols["s"].append(idx[s])
        cols["t"].append(idx[t])
        cols["osm"].append(osm_code(osm_id))
        cols["kind"].append(KINDS.index(kind) if kind in KINDS else KINDS.index("footway"))
        cols["len"].append(round(length * 100))
        cols["grade"].append(round(grade * 10000))
        cols["curb"].append(CURBS.index(curb) if curb in CURBS else -1)
        # bit 1 steep ramp, bit 2 worn ramp, bit 3 estimated sidewalk (no map or city data, see generate_sidewalks.py)
        cols["flags"].append((1 if steep else 0) | (2 if poor else 0) | (4 if origin == "estimated" else 0))
        cols["surface"].append(surface_code(surface))
        cols["name"].append(name_code(name))
        cols["street"].append(street_code(street))
        cols["side"].append(SIDES.index(side) if side in SIDES else -1)
        coords = json.loads(gj)["coordinates"]
        cols["gn"].append(len(coords))
        for x, y in coords:
            ix, iy = round(x * 1e6), round(y * 1e6)
            cols["g"] += [ix - px, iy - py]
            px, py = ix, iy

    s, w, n, e = AREAS[area]
    out = {
        "version": 1,
        "area": area,
        "bbox": [w, s, e, n],
        "generated": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "kinds": KINDS,
        "curbs": CURBS,
        "surfaces": surfaces,
        "names": names,
        "streets": streets,
        "sides": SIDES,
        "nodes": nodes,
        "edges": {k: v for k, v in cols.items()},
        "osm_count": len(osm_ids),
    }

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    path = OUT_DIR / f"graph-{area}.json"
    path.write_text(json.dumps(out, separators=(",", ":")))
    mb = path.stat().st_size / 1e6
    print(f"Wrote {path.relative_to(ROOT)}: {len(node_rows)} nodes, {len(edge_rows)} edges, {mb:.1f} MB")
    # the iOS app bundles the same graph and routes on the phone
    ios = ROOT / "ios" / "Even" / "Even" / "Data"
    if ios.is_dir():
        (ios / path.name).write_bytes(path.read_bytes())
        print(f"Copied to {(ios / path.name).relative_to(ROOT)}")


if __name__ == "__main__":
    main()
