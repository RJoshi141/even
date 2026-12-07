# Pipeline

Turns open data into the two files the iOS app routes on, offline: the sidewalk graph
(`graph-sf.json`, about 10 MB) and Muni + BART schedules (`transit-sf.json`).

Needs Docker running (`docker compose up -d db` from the repo root), `.env` (copy `.env.example`)
and [osmium-tool](https://osmcode.org/osmium-tool/) (`brew install osmium-tool`).

## Downloads

Put these in `pipeline/data/`, which is gitignored. Everything else is fetched by the scripts.

| File | From |
| --- | --- |
| `SanFrancisco.osm.pbf` | [BBBike](https://download.bbbike.org/osm/bbbike/SanFrancisco/). Don't use Overpass, it rate-limits a citywide fetch. |
| `muni_gtfs.zip` | [SFMTA GTFS](https://www.sfmta.com/reports/gtfs-transit-data), after accepting its license |
| `bart_gtfs.zip` | [BART GTFS](https://www.bart.gov/dev/schedules/google_transit.zip) |

## Run order

```bash
cd pipeline
uv sync                         # first time only
uv run extract_osm.py           # OSM sidewalks, crossings, steps, elevators, curbs and streets from the .pbf
uv run generate_sidewalks.py    # fill in the sidewalks OSM is missing (see below)
uv run load_osm.py sf           # load OSM + generated ways into PostGIS
uv run elevation.py sf          # USGS elevation, signed grade per 15 m+ run
uv run fetch_curb_ramps.py      # DataSF curb ramp inventory
uv run match_curbs.py sf        # curb status at both ends of every crosswalk
uv run build_graph.py sf        # routable nodes and edges
uv run name_edges.py sf         # street names and sides, for directions
uv run export_web.py sf         # pack the graph, copy it into the iOS app
uv run build_transit.py         # pack Muni + BART, copy it into the iOS app
```

The area is `sf` (the whole city). `sf-core` is the earlier Downtown, SoMa and Mission graph the web
app still uses; most scripts default to it, so pass `sf` explicitly.

## Steps

1. **OSM.** `extract_osm.py` reads the BBBike extract with osmium and writes the same JSON
   `fetch_osm.py` used to get from Overpass.
2. **Missing sidewalks.** OSM maps sidewalks for only part of the city. For every block face with
   none, `generate_sidewalks.py` decides from the strongest evidence: DataSF's sidewalk widths
   (`city`), the street's own sidewalk tags (`osm_tag`), or, on residential streets, an assumed
   sidewalk (`estimated`, which routing charges x1.25). It writes `data/generated_sf.html` to check
   the result on a map.
3. **Elevation.** USGS 1/3 arc-second DEM sampled along every path, cut into runs of 15 m or more,
   each with a signed grade so uphill and downhill differ.
4. **Curbs.** DataSF stores ramps at the intersection center with a corner label (NE, SW...).
   `match_curbs.py` finds the intersection nearest each crosswalk end and picks the corner by bearing.
   DataSF wins when it has a definite answer; OSM kerb tags fill the gaps. 75% of crosswalk ends
   citywide have a known curb.
5. **Graph.** Ways split at every junction, with slope and curb status on each edge.
   `edges.origin` records where a sidewalk came from: `osm`, `city`, `osm_tag` or `estimated`.
6. **Names.** Each sidewalk gets the street it runs along and its side, each crosswalk the street it
   crosses.
7. **Export.** One columnar, integer-packed JSON file. The iOS app and the web app read the same format.
8. **Transit.** `build_transit.py` keeps stops inside SF that are within 80 m of the graph, snapped to
   it with the sidewalk slope there, plus each line's stop patterns, weekday/Saturday/Sunday
   timetables, its GTFS street shape (simplified to 3 m) and each stop's 511 stop code for live
   arrivals. Muni Metro platforms count as accessible from SFMTA's own list, in the script. Cable cars
   are left out. Muni data is reproduced with permission granted by the City and County of San Francisco.

Rerun `export_web.py` whenever the graph changes, and `build_transit.py` after it (it snaps stops onto
the exported graph) or when the GTFS feeds are updated.

## Checks

- `coverage_sf.py`: how much of each neighborhood has sidewalks mapped in OSM.
- `check_sidewalk_widths.py`: how many of the gaps DataSF's sidewalk widths can fill.

## Later

- Resolve mixed corners (one ramp exists, one missing) using DataSF's Left/Right labels, calibrated
  against OSM curb tags.
