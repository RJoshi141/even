"""Give every graph edge a street name, so directions can say "Valencia St", not "the sidewalk".

Usage: uv run name_edges.py [area]   (default: sf, run after build_graph.py)

  sidewalks, paths, steps  the street running alongside (within 25 m, roughly parallel)
                           and which side of it: "Valencia St", "west"
  crosswalks               the street being crossed: "16th St"

Streets come from data/osm_<area>.json (extract_osm.py). Writes edges.street and edges.side;
export_web.py ships them to the apps.
"""
import json
import math
import os
import sys
from collections import Counter
from pathlib import Path

import psycopg
from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = Path(__file__).parent / "data"

STREETS = {"primary", "primary_link", "secondary", "secondary_link", "tertiary", "tertiary_link",
           "trunk", "trunk_link", "residential", "unclassified", "living_street"}
ALONG_M = 25        # a sidewalk's street is this close to it...
PARALLEL = 30       # ...and within this many degrees of its direction
CROSS_M = 15        # a crosswalk's street passes this close to its middle...
ACROSS = 45         # ...at more than this angle

LAT0, LON0 = 37.77, -122.44
KX, KY = 111320 * math.cos(math.radians(LAT0)), 110540


def xy(lon, lat):
    return ((lon - LON0) * KX, (lat - LAT0) * KY)


def angle_between(u, v):
    a = abs(math.degrees(math.atan2(u[1], u[0]) - math.atan2(v[1], v[0]))) % 180
    return min(a, 180 - a)


def closest(p, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    t = max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / ((dx * dx + dy * dy) or 1e-9)))
    return (a[0] + dx * t, a[1] + dy * t)


def compass4(dx, dy):
    """Which way a vector points, as the side of a street: north, east, south or west."""
    deg = math.degrees(math.atan2(dx, dy)) % 360
    return ["north", "east", "south", "west"][int(((deg + 45) % 360) // 90)]


class Streets:
    """Named street segments in a spatial hash."""

    def __init__(self, elements, cell=50):
        self.cell, self.cells = cell, {}
        for e in elements:
            if e["type"] != "way" or e["tags"].get("highway") not in STREETS or not e["tags"].get("name"):
                continue
            pts = [xy(g["lon"], g["lat"]) for g in e["geometry"]]
            for a, b in zip(pts, pts[1:]):
                seg = (a, b, e["tags"]["name"])
                for gx in range(int(min(a[0], b[0]) // cell), int(max(a[0], b[0]) // cell) + 1):
                    for gy in range(int(min(a[1], b[1]) // cell), int(max(a[1], b[1]) // cell) + 1):
                        self.cells.setdefault((gx, gy), []).append(seg)

    def near(self, p, r):
        seen = set()
        for gx in range(int((p[0] - r) // self.cell), int((p[0] + r) // self.cell) + 1):
            for gy in range(int((p[1] - r) // self.cell), int((p[1] + r) // self.cell) + 1):
                for seg in self.cells.get((gx, gy), ()):
                    if id(seg) not in seen:
                        seen.add(id(seg))
                        yield seg


def along(pts, streets):
    """(street, side) for a sidewalk-like edge: vote over points along it, nearest parallel street wins."""
    votes, sides = Counter(), {}
    total = sum(math.dist(a, b) for a, b in zip(pts, pts[1:])) or 1
    for a, b in zip(pts, pts[1:]):
        L = math.dist(a, b)
        if L < 0.5:
            continue
        d = (b[0] - a[0], b[1] - a[1])
        n = max(1, round(L / 10))
        for k in range(n):
            t = (k + 0.5) / n
            p = (a[0] + d[0] * t, a[1] + d[1] * t)
            best = None
            for s0, s1, name in streets.near(p, ALONG_M):
                if angle_between(d, (s1[0] - s0[0], s1[1] - s0[1])) > PARALLEL:
                    continue
                q = closest(p, s0, s1)
                dist = math.dist(p, q)
                if dist <= ALONG_M and (best is None or dist < best[0]):
                    best = (dist, name, q)
            if best:
                _, name, q = best
                votes[name] += L / n
                sides.setdefault(name, Counter())[compass4(p[0] - q[0], p[1] - q[1])] += L / n
    if not votes:
        return None, None
    name, length = votes.most_common(1)[0]
    if length < 0.4 * total:
        return None, None      # mostly not beside any one street (a corner, a plaza)
    return name, sides[name].most_common(1)[0][0]


def crossed(pts, streets):
    """The street a crosswalk crosses: nearest street to its middle running across it."""
    a, b = pts[0], pts[-1]
    d = (b[0] - a[0], b[1] - a[1])
    mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    best = None
    for s0, s1, name in streets.near(mid, CROSS_M):
        if angle_between(d, (s1[0] - s0[0], s1[1] - s0[1])) < ACROSS:
            continue
        dist = math.dist(mid, closest(mid, s0, s1))
        if dist <= CROSS_M and (best is None or dist < best[0]):
            best = (dist, name)
    return best[1] if best else None


def main():
    area = sys.argv[1] if len(sys.argv) > 1 else "sf"
    src = DATA_DIR / f"osm_{area}.json"
    if not src.exists():
        sys.exit(f"{src.name} not found, run extract_osm.py {area} first")
    load_dotenv(ROOT / ".env")
    db_url = os.environ.get("DATABASE_URL") or sys.exit("DATABASE_URL missing, copy .env.example to .env")

    streets = Streets(json.loads(src.read_text())["elements"])
    with psycopg.connect(db_url) as conn, conn.cursor() as cur:
        cur.execute("SELECT id, kind, ST_AsGeoJSON(geom) FROM edges")
        rows = cur.fetchall()
        if not rows:
            sys.exit("No edges found, run build_graph.py first")

        out, counts = [], Counter()
        for eid, kind, gj in rows:
            pts = [xy(lon, lat) for lon, lat in json.loads(gj)["coordinates"]]
            if kind == "crossing":
                street, side = crossed(pts, streets), None
            elif kind == "elevator":
                street, side = None, None
            else:
                street, side = along(pts, streets)
            counts[(kind == "crossing", street is not None)] += 1
            if street:
                out.append((eid, street, side))

        cur.execute("ALTER TABLE edges ADD COLUMN IF NOT EXISTS street text, ADD COLUMN IF NOT EXISTS side text")
        cur.execute("UPDATE edges SET street = NULL, side = NULL")
        cur.execute("CREATE TEMP TABLE names (id int, street text, side text)")
        with cur.copy("COPY names (id, street, side) FROM STDIN") as cp:
            for r in out:
                cp.write_row(r)
        cur.execute("UPDATE edges e SET street = n.street, side = n.side FROM names n WHERE e.id = n.id")
        conn.commit()

    walk_named, walk_all = counts[(False, True)], counts[(False, True)] + counts[(False, False)]
    cross_named, cross_all = counts[(True, True)], counts[(True, True)] + counts[(True, False)]
    print(f"Sidewalks and paths named: {walk_named}/{walk_all} ({walk_named / max(walk_all, 1):.0%})")
    print(f"Crosswalks named:          {cross_named}/{cross_all} ({cross_named / max(cross_all, 1):.0%})")


if __name__ == "__main__":
    main()
