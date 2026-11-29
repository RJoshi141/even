# Pipeline

Turns open data into the sidewalk graph Even routes on.

```bash
cd pipeline
uv sync                 # first time only
uv run fetch_osm.py     # download OSM sidewalks, crossings, curbs, elevators
uv run load_osm.py      # load into PostGIS, print coverage, write a GeoJSON preview
uv run elevation.py     # sample USGS elevation, compute slope per segment
uv run fetch_curb_ramps.py  # download DataSF curb ramp inventory
uv run match_curbs.py   # curb status at both ends of every crosswalk
uv run build_graph.py   # routable graph (nodes + edges), connectivity check, demo routes
uv run export_web.py    # pack the graph into web/public/data/ for the web app
```

Raw downloads go in `pipeline/data/`, which is gitignored.

## Steps

1. **OSM ingest** (done): sidewalks, crossings, steps, elevators, curb nodes.
2. **Curb ramps** (done): DataSF curb ramp inventory matched to both ends of every OSM crosswalk. DataSF wins when it has a definite answer, OSM kerb tags fill the gaps.
3. **Elevation** (done): USGS 10 m DEM sampled at segment ends, paths cut into 15 m+ runs, signed grade per run.
4. **Graph** (done): ways split at every junction, cut into 15 m+ runs with slope, crossings carry curb status. `nodes` + `edges` tables for pgRouting.
5. **Web export** (done): the same graph as one columnar JSON file, integer-packed, so the web app can route in the browser. Re-run it whenever the graph is rebuilt.

## Later

- Resolve mixed corners (one ramp exists, one missing) using DataSF's Left/Right labels, calibrated against OSM curb tags.
