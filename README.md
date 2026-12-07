<p align="center">
  <img src="docs/images/app-icon.png" width="112" alt="Even app icon">
</p>

<h1 align="center">Even</h1>

<p align="center">
  <b>Directions that know the hills.</b><br>
  Step-free routes for wheelchairs, walkers and strollers in San Francisco.
</p>

<p align="center">
  <img src="docs/images/hero-v2.png" alt="Even on iPhone: tapping a sidewalk, a route to Mission Dolores Park, and turn-by-turn directions">
</p>

Regular map apps send everyone the same way. In San Francisco that can mean a 15% hill, a corner with no curb ramp, or a staircase in the middle of the route. Even plans around how you get around: how steep you can go up, how steep you can go down, and whether you need a ramp at every curb. It then shows you why it picked the route it did.

**Status:** early build. The iOS app covers all of San Francisco (3,452 km of sidewalk, curb status known at 75% of crosswalk ends) and plans every route on the phone, offline. It also plans Muni and BART trips with stops you can actually board at. The web app is parked on the earlier Downtown, SoMa and Mission build.

## The app

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/images/route-v2.png" alt="Route on the map"></td>
    <td align="center" width="33%"><img src="docs/images/trip-info-v2.png" alt="Trip info pop-up"></td>
    <td align="center" width="33%"><img src="docs/images/directions-v2.png" alt="Directions pop-up"></td>
  </tr>
  <tr>
    <td><b>One route, colored by slope.</b> Green is easy, amber is moderate. Square markers flag curb ramps that are steep, worn or unsurveyed.</td>
    <td><b>Trip info.</b> The slope profile against your limits, the steepest climb and descent, and what to watch for on the way.</td>
    <td><b>Directions.</b> Each step lists its length, slope and curb status, so nothing is a surprise at the corner.</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/inspect-v2.png" alt="Inspecting a sidewalk"></td>
    <td align="center"><img src="docs/images/profiles-v2.png" alt="Mobility profile picker"></td>
    <td align="center"><img src="docs/images/slope-layer-v2.png" alt="Slope layer over the neighborhood"></td>
  </tr>
  <tr>
    <td><b>Tap any sidewalk.</b> See its incline, length and surface, and whether it works both ways for you. Start or end a route there.</td>
    <td><b>How you get around.</b> Manual wheelchair, power wheelchair, walker or cane, or stroller. Each one sets its own limits.</td>
    <td><b>Slope layer.</b> Every sidewalk in the area, colored by grade, so you can read the neighborhood at a glance.</td>
  </tr>
</table>

<p align="center">
  <img src="docs/images/legend-v2.png" width="300" alt="Map legend">
</p>

## Transit

- **Trips by Muni and BART**, with up to one transfer. The walks to, between and from stops are routed with your own limits.
- **Only stops you can use:** a bus stop counts unless the sidewalk there is too steep for the ramp (over 8.33%), Muni Metro only at SFMTA's accessible platforms, and BART stations, which all have elevators.
- **Live elevators.** A BART station with an elevator out, or a Muni Metro station SFMTA marks not accessible, drops out of trip planning until it's back. Single Muni elevators out at an open station show up so you know which entrance to use.
- **Stops on the map.** Zoom in and every stop shows up, faded where you can't board. Tap one for its lines, the next departures (live from 511.org when available), Muni's alerts for that stop, the sidewalk slope where you wait, and the curb ramps at the crosswalks around it.

## How it works

1. **Sidewalks.** OpenStreetMap sidewalks, crossings, steps and elevators, from a BBBike extract of the city. Where OSM has no sidewalk, Even fills one in from DataSF's sidewalk widths or the street's own tags, and marks the rest of residential streets as "estimated", which costs a little extra.
2. **Slope.** Every path is cut into runs of 15 m or more, and each run gets a signed grade from the USGS 1/3 arc-second elevation model, so uphill and downhill are scored separately.
3. **Curbs.** DataSF's curb ramp inventory is matched to both ends of every crosswalk by corner and bearing, with OSM kerb tags filling the gaps.
4. **Street names.** Every sidewalk learns the street it runs along and which side it's on, and every crosswalk the street it crosses, so directions read "Continue on the west side of Valencia St".
5. **Routing on the phone.** The graph is exported as one integer-packed file bundled into the app. A Swift Dijkstra uses a cost built from your profile: anything over your limits is impassable, and unknown or worn ramps cost extra. If nothing fits the whole way, Even gets you as close as it can and tells you how far is left.
6. **Transit.** Muni and BART GTFS are packed into a second file: stops snapped to the sidewalk graph, each line's stop patterns, timetables and street shapes. RAPTOR plans the rides on the phone.

## Repo

| Folder | What's inside |
| --- | --- |
| `pipeline/` | Python scripts that build the sidewalk graph and the transit file from open data. See [pipeline/README.md](pipeline/README.md). |
| `db/` | Postgres 16 with PostGIS and pgRouting, plus the schema. Only the pipeline uses it. |
| `ios/` | SwiftUI app: MapLibre map, on-device router and transit planner. |
| `api/` | FastAPI service. Older; the app no longer calls it, but its cost rules are kept in sync. See [api/README.md](api/README.md). |
| `web/` | Web app: React, MapLibre and the routing ported to TypeScript. Still on the earlier three-neighborhood graph. See [web/README.md](web/README.md). |
| `docs/` | Case study notes, research and README images. |

## Run it locally

Requires Docker, Python 3.12+, [uv](https://github.com/astral-sh/uv), [osmium-tool](https://osmcode.org/osmium-tool/) (`brew install osmium-tool`) and Xcode 26.

Download into `pipeline/data/` (gitignored):

- `SanFrancisco.osm.pbf` from [BBBike](https://download.bbbike.org/osm/bbbike/SanFrancisco/)
- `muni_gtfs.zip` from [SFMTA](https://www.sfmta.com/reports/gtfs-transit-data), after accepting its license
- `bart_gtfs.zip` from [BART](https://www.bart.gov/dev/schedules/google_transit.zip)

```bash
# database
cp .env.example .env
docker compose up -d db

# build the graph and transit file (see pipeline/README.md for what each step does)
cd pipeline && uv sync
uv run extract_osm.py && uv run generate_sidewalks.py
uv run load_osm.py sf && uv run elevation.py sf
uv run fetch_curb_ramps.py && uv run match_curbs.py sf
uv run build_graph.py sf && uv run name_edges.py sf
uv run export_web.py sf && uv run build_transit.py
```

`export_web.py` and `build_transit.py` copy their files into `ios/Even/Even/Data/`. Then open `ios/Even/Even.xcodeproj` and press ⌘R. No server needed.

Live Muni times and stop alerts need a free [511.org token](https://511.org/open-data/token). Copy `ios/Secrets.example.plist` to `ios/Even/Even/Secrets.plist` (gitignored) and put the token in it. Without it, the app shows scheduled times.

## Data sources

- Sidewalks, crossings and streets: © OpenStreetMap contributors, under the [ODbL](https://www.openstreetmap.org/copyright), via [BBBike](https://extract.bbbike.org)
- Map tiles: [OpenFreeMap](https://openfreemap.org), © OpenMapTiles
- Curb ramps and sidewalk widths: [DataSF](https://datasf.org)
- Elevation: USGS 3D Elevation Program
- Muni schedules: SFMTA GTFS. Reproduced with permission granted by the City and County of San Francisco.
- BART schedules and elevator status: [BART](https://www.bart.gov/schedules/developers)
- Live Muni arrivals and alerts: [511.org](https://511.org/open-data)
- Muni Metro elevator status: [SFMTA](https://www.sfmta.com/elevators)

## License

Code is MIT licensed. Map and transit data keep their original licenses and terms, listed above.
