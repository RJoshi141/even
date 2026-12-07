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
9. `build_transit.py`      Muni + BART GTFS (`data/muni_gtfs.zip`, `data/bart_gtfs.zip`) into `transit-sf.json`:
                           stops, patterns, and each pattern's GTFS shape with a cut per stop (rides draw along streets).
10. `fetch_blue_zones.py`  SFMTA Blue Curb Spaces (DataSF g69s-9jxr) into `parking-sf.json`. Drops placeholder points
                           (thousands of signs piled on two coordinates) and merges signs of one space.

DataSF moved to `data.sf.gov`; `data.sfgov.org` now answers with an HTML redirect page, not JSON. Point older fetch
scripts (e.g. `fetch_curb_ramps.py`) at the new host before re-running them.

Checks: `coverage_sf.py` (OSM sidewalk coverage by neighborhood), `check_sidewalk_widths.py`.
`pipeline/data/` is gitignored and holds all downloads.

iOS API keys live in `ios/Even/Even/Secrets.plist` (gitignored, template `ios/Secrets.example.plist`), read by
`Engine/Secrets.swift`. Never paste keys into chat or commit them. 511.org tokens are rate-limited (60 requests/hour by default).

## Routing rules (keep these the same in Swift, API and web)

- Impassable: over the profile's uphill/downhill limit in that direction, steps (if avoided), barrier curbs (if ramps required).
- Cost in effective meters: `length * (1 + |grade|/10)`, x1.5 unknown curb, x4 steep/worn ramp, x1.25 estimated sidewalk.
- Profiles live in `api/models.py` PRESETS and `Engine/Copy.swift` (manual/power wheelchair, walker, stroller).

## Transit

RAPTOR in `Engine/Transit.swift`, up to one transfer, walks routed with Even's own router.
Board only where the profile can: buses unless the stop's sidewalk is over 8.33%, Muni Metro at SFMTA's
accessible platforms (list in `build_transit.py`), BART anywhere. That rule lives once, in `TransitData.boarding`;
the planner and the stop card both use it. Live BART elevator outages
(`Engine/ElevatorStatus.swift`, BART's public key) close affected SF stations. Muni Metro elevators come from
SFMTA's status page (`Engine/MuniElevators.swift`, parses sfmta.com/elevator-status/elevatorstatus.php, not an
official API): a station SFMTA marks not accessible closes its Muni stops; single elevators out at an open
station (e.g. Powell's Hallidie Plaza, out since 2020) only show in the stop card and Details. Muni data needs the
attribution line "Reproduced with permission granted by the City and County of San Francisco".
Feed quirks: Muni pads `route_color` with a trailing space (stripped in the pipeline and in `Color(gtfs:)`);
511 wants GTFS `stop_code` (14015), not `stop_id` (4015); 511 replies gzip + a UTF-8 BOM. The white hollow
circles on the map are the basemap's own station POIs, not Even's stop marks.

## Working with Ritika

- She builds in Xcode (⌘R) and runs the pipeline herself; she commits manually.
- Swift compiles from here: `xcodebuild -project ios/Even/Even.xcodeproj -scheme Even -destination 'generic/platform=iOS Simulator' build`
  (use a scratch `-derivedDataPath`). Still ask her to try it on device; VoiceOver can't be checked from here.
- Write tight inline comments and plain, concise copy. No em dashes.
- UI style: neo-brutalist (thick ink borders, hard shadows), Helvetica, blue as the only accent, dark cards.

## Where things stand / next up

Done: citywide graph (3,452 km, 75% curb coverage), street-name directions (iOS), transit with map
drawing, hill chips on the map, live BART elevators, profile dropdown, foldable map tools (legend, stops,
fit, style, help; the slope layer button was removed at Ritika's request, MapStage still supports it).
Stops layer (zoom 15.5+, toggle in map tools, faded where you can't board) and stop card (`UI/StopCard.swift`:
who can board, next scheduled departures, sidewalk slope, crosswalk curbs within 60 m marked on the map).
GTFS route shapes: rides follow the streets (`TransitData.ridePath`). README and pipeline README updated for citywide + transit.
Live Muni arrivals in the stop card (`Engine/Arrivals.swift`, 511 StopMonitoring by `stops.code`, matched by
line + headsign, every 2 min while a card is open) and Muni stop alerts (`Engine/StopAlerts.swift`, 511
servicealerts, every 5 min; amber in the card, "!" on the map for alerts naming 10 stops or fewer).
Live Muni Metro elevators (SFMTA status page, every 5 min with BART's).
Blue zone parking (Dec 2026): "P" in map tools turns the layer on and opens `UI/ParkingCard.swift` on the blue zone
nearest B (A in Reach): curb slope where you get out, minutes to B within your limits (one backward `walkTimes`
search, `Router.timeNear`), and the next 3 within 600 m. Zoomed out only those few show; from zoom 15.5 every
zone inside the ring. "Park here" makes it A.
Icons over words: the sign's bullets are icon + number (`UI/Glyphs.swift`: slope wedge up/down, stairs, elevator,
parking mark); Details' "Watch for" chips use the map's curb markers.
Elevator outages are loud (`ElevatorBanner` in `UI/Glyphs.swift`): amber block = out but station open, red = closed
to you. In the stop card, each trip card that uses such a station, and on the sign for the chosen trip; Details keeps only a quiet "checked live" line
(`Plan.elevatorWarnings`). Stop marks get an elevator badge (`Plan.elevatorFlag`), and the "Or ride" row too.
VoiceOver pass: reading order (trip card, sign, tools, map), headers, cards take focus when they open, route
changes are announced, spoken labels for the sign bullets and live times, profile menu and tour are modal.

Next, in order:
0. Confirm on device: stop marks show (bus button blue, zoom 15.5+), stop card, live times, alerts, Muni elevators,
   parking layer and card, and a VoiceOver run-through (Settings > Accessibility > VoiceOver).
1. Check launch time with the 10 MB graph. TestFlight is on hold (Ritika's call, Dec 2026).
2. BART live departures in the stop card (BART's own etd API; Muni live times are in).
3. README screenshots in `docs/images/` are from the old three-neighborhood build: retake with transit and the stop card.
   Later: off-street accessible parking (garages), live navigation, audio.
