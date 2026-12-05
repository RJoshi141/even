# Even

Step-free directions for San Francisco: wheelchairs, walkers, strollers. Routes around steep hills,
missing curb ramps and broken elevators, and explains why. iOS first; the web app is parked.

## How it fits together

Routing runs **on the phone**, not a server. The pipeline builds a sidewalk graph in Postgres, then
exports it as JSON that's bundled into the app.

- `pipeline/`  Python (uv). Builds the graph from open data. See run order below.
- `db/`        Postgres 16 + PostGIS + pgRouting in Docker (`docker compose up -d db`). Schema in `db/schema/`.
- `ios/Even/`  SwiftUI app. MapLibre map (`Map/`), on-device router (`Engine/Router.swift`), transit planner
               (`Engine/Transit.swift`), UI (`UI/`). Data bundled from `ios/Even/Even/Data/`.
- `api/`       FastAPI service. Older; the app no longer calls it. Keep its cost rules in sync with the Swift router.
- `web/`       React app on the same graph format. Still on the old Downtown/SoMa/Mission graph and old directions.

## Pipeline run order (citywide, area `sf`)

Needs Docker running and `.env` (copy `.env.example`). Run from `pipeline/` with `uv run`:

1. `extract_osm.py`        reads `data/SanFrancisco.osm.pbf` (BBBike extract) with osmium. Overpass rate-limits us, don't use it.
2. `generate_sidewalks.py` fills sidewalks OSM is missing: DataSF widths > OSM tags > "estimated" on residential streets.
3. `load_osm.py sf`        loads OSM + generated ways into PostGIS.
4. `elevation.py sf`       USGS DEM, signed grade per 15 m+ run.
5. `fetch_curb_ramps.py` then `match_curbs.py sf`   DataSF curb ramps onto crosswalk ends.
6. `build_graph.py sf`     nodes/edges for pgRouting. `edges.origin` = osm | city | osm_tag | estimated.
7. `name_edges.py sf`      street name + side for sidewalks, crossed street for crosswalks (for directions).
8. `export_web.py sf`      writes `web/public/data/graph-sf.json` and copies it into the iOS app.
9. `build_transit.py`      Muni + BART GTFS (`data/muni_gtfs.zip`, `data/bart_gtfs.zip`) into `transit-sf.json`.

Checks: `coverage_sf.py` (OSM sidewalk coverage by neighborhood), `check_sidewalk_widths.py`.
`pipeline/data/` is gitignored and holds all downloads.

## Routing rules (keep these the same in Swift, API and web)

- Impassable: over the profile's uphill/downhill limit in that direction, steps (if avoided), barrier curbs (if ramps required).
- Cost in effective meters: `length * (1 + |grade|/10)`, x1.5 unknown curb, x4 steep/worn ramp, x1.25 estimated sidewalk.
- Profiles live in `api/models.py` PRESETS and `Engine/Copy.swift` (manual/power wheelchair, walker, stroller).

## Transit

RAPTOR in `Engine/Transit.swift`, up to one transfer, walks routed with Even's own router.
Board only where the profile can: buses unless the stop's sidewalk is over 8.33%, Muni Metro at SFMTA's
accessible platforms (list in `build_transit.py`), BART anywhere. Live BART elevator outages
(`Engine/ElevatorStatus.swift`, BART's public key) close affected SF stations. Muni data needs the
attribution line "Reproduced with permission granted by the City and County of San Francisco".

## Working with Ritika

- She builds in Xcode (⌘R) and runs the pipeline herself; she commits manually.
- Swift changes can't be compiled from here, so say so and ask for build errors.
- Write tight inline comments and plain, concise copy. No em dashes.
- UI style: neo-brutalist (thick ink borders, hard shadows), Helvetica, blue as the only accent, dark cards.

## Where things stand / next up

Done: citywide graph (3,452 km, 75% curb coverage), street-name directions (iOS), transit with map
drawing, hill chips on the map, live BART elevators, profile dropdown, foldable map tools.

Next, in order:
1. Bus stop card (tap a stop: routes, slope, nearby curb ramps) and a stops layer.
2. Real GTFS route shapes so rides follow streets instead of stop-to-stop lines.
3. Live arrivals + Muni elevator alerts via a 511 API key.
4. TestFlight (needs an Apple Developer account); check launch time with the 10 MB graph.
5. Update README and pipeline README for the citywide version; later VoiceOver audit, live navigation, audio.
