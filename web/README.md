# Web

Even in the browser. Same routes, same rules as the API, with no server: the sidewalk graph ships as one static file and the routing runs on the page.

```bash
cd pipeline && uv run export_web.py   # writes web/public/data/graph-sf-core.json
cd ../web
npm install
npm run dev                           # http://localhost:5173
```

## How it fits together

| File | What it does |
| --- | --- |
| `src/lib/graph.ts` | Unpacks the exported graph into typed arrays, with an adjacency list per node. |
| `src/lib/routing.ts` | A port of `api/routing.py`: profile costs, Dijkstra, the closest-reachable fallback, segments, summary, turn-by-turn, tap to inspect and the slope layer. Plus `reach`: a time-bounded search that clips edges where time runs out. |
| `src/components/MapView.tsx` | MapLibre map: slope-colored route, curb markers, draggable A and B pins, the slope layer. |
| `src/App.tsx` | Layout and state. Sidebar on desktop, full-screen map with floating cards on phones, like the iOS app. |

Place search uses [Photon](https://photon.komoot.io) (OpenStreetMap). The basemap is [OpenFreeMap](https://openfreemap.org) Positron.

## The ring

The map is printed in two plates, like a risograph. The orange plate covers everything. A second map
in a reversed paper style sits inside a circle and moves with the first, clipped to the ring
(`src/components/MapView.tsx`, `src/lib/riso.ts`). The rim, the number badge and the curved labels are
an SVG layer that follows the ring as you pan and zoom (`src/components/Ring.tsx`).

- **Route:** the ring frames the trip. The badge is the minutes, and the rim reads the distance, the
  steepest climb and drop, and the curbs to watch. Each step is a stop on the line.
- **Reach:** the ring is centered on A and its size is the time. Turn the badge like a dial: it follows
  the pointer around the rim, and its distance from the center sets the minutes. The labels travel with it
  and flip to stay upright. The slider and arrow keys work too. Ink marks every path you can get to in that time within your limits. Dotted paths are
  ruled out by a hill, steps or a missing ramp. Stations inside turn black when you can reach them, and
  the list routes you there in one click.

## What the web adds

- **Live re-routing.** Drag A or B and the route follows every frame.
- **Chart to map.** Hover the slope profile or a direction step and the spot lights up on the map.
- **A plan you can hide.** Collapse the sidebar (or press `[`) for a full-width map.
- **Shareable routes.** The address bar always holds the current trip, so a link opens the same route.
- **The whole slope layer at once.** No "zoom in" limit, since there's no server to protect.

## Tests

`src/lib/routing.test.ts` plans routes and inspects spots in both the browser port and the Python API, on the same graph, and checks they agree. Run the API first, then:

```bash
EVEN_API=http://localhost:8000 npm test
```

Most routes match word for word. When two paths are nearly tied, the two can pick different ones, so those only need the same verdict and length.

## Deploy

`.github/workflows/pages.yml` builds this folder and publishes it to GitHub Pages on every push to `main` that touches `web/`. In the repo settings, set Pages to deploy from GitHub Actions. Commit the exported graph file, since the build doesn't run the pipeline.
