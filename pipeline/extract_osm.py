"""Turn BBBike's SF extract into the same osm_<area>.json fetch_osm.py writes, no Overpass needed.

Usage: uv run extract_osm.py [area]   (default: sf)
Needs data/SanFrancisco.osm.pbf and osmium-tool (brew install osmium-tool).
Writes data/osm_<area>.json with sidewalks, crossings, paths, steps, elevators,
curb and crossing nodes, plus the streets generate_sidewalks.py works from.
"""
import json
import shutil
import subprocess
import sys
from collections import Counter
from pathlib import Path

from areas import AREAS

DATA_DIR = Path(__file__).parent / "data"
PBF = DATA_DIR / "SanFrancisco.osm.pbf"

STREETS = {"primary", "primary_link", "secondary", "secondary_link", "tertiary", "tertiary_link",
           "trunk", "trunk_link", "residential", "unclassified", "living_street"}
PEDESTRIAN = {"footway", "pedestrian", "steps", "elevator"}   # same set fetch_osm.py asks Overpass for


def keep_way(tags):
    return tags.get("highway") in STREETS | PEDESTRIAN


def keep_node(tags):
    return "kerb" in tags or tags.get("highway") in ("crossing", "elevator")


def main():
    area = sys.argv[1] if len(sys.argv) > 1 else "sf"
    if area not in AREAS:
        sys.exit(f"Unknown area '{area}'. Options: {', '.join(AREAS)}")
    if not PBF.exists():
        sys.exit(f"{PBF.name} missing. Download it:\n  curl -L -o data/SanFrancisco.osm.pbf "
                 "https://download.bbbike.org/osm/bbbike/SanFrancisco/SanFrancisco.osm.pbf")
    if not shutil.which("osmium"):
        sys.exit("osmium not found. Run: brew install osmium-tool")

    filtered = DATA_DIR / "sf_pedestrian.osm.pbf"
    seq = DATA_DIR / "sf_pedestrian.geojsonseq"
    print("Filtering the extract with osmium...")
    subprocess.run(["osmium", "tags-filter", str(PBF), "w/highway", "n/kerb", "n/highway=crossing,elevator",
                    "-o", str(filtered), "--overwrite"], check=True)
    subprocess.run(["osmium", "export", str(filtered), "-f", "geojsonseq", "-o", str(seq), "--overwrite",
                    "--geometry-types=point,linestring", "--attributes=type,id"], check=True)

    s, w, n, e = AREAS[area]
    inside = lambda lon, lat: s <= lat <= n and w <= lon <= e
    elements = []
    # split on newlines only: splitlines() also breaks on the \x1e record separator each line starts with
    for line in seq.read_text().split("\n"):
        line = line.strip("\x1e \r")
        if not line:
            continue
        f = json.loads(line)
        props, geom = f["properties"], f["geometry"]
        tags = {k: v for k, v in props.items() if not k.startswith("@")}
        if props.get("@type") == "node" and geom["type"] == "Point":
            lon, lat = geom["coordinates"]
            if keep_node(tags) and inside(lon, lat):
                elements.append({"type": "node", "id": props["@id"], "lat": lat, "lon": lon, "tags": tags})
        elif props.get("@type") == "way" and geom["type"] == "LineString":
            coords = geom["coordinates"]
            if keep_way(tags) and any(inside(lon, lat) for lon, lat in coords):
                elements.append({"type": "way", "id": props["@id"], "tags": tags,
                                 "geometry": [{"lat": lat, "lon": lon} for lon, lat in coords]})

    out = DATA_DIR / f"osm_{area}.json"
    out.write_text(json.dumps({"elements": elements}))
    kinds = Counter(e["type"] if e["type"] == "node" else
                    "street" if e["tags"].get("highway") in STREETS else "pedestrian way" for e in elements)
    print(f"Saved {out.name}: " + ", ".join(f"{v} {k}s" for k, v in kinds.items()))


if __name__ == "__main__":
    main()
