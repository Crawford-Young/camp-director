# camp-director

A Roblox tycoon where you run a summer camp and keep track of the campers. Written as files and synced into Studio with [Rojo](https://rojo.space).

## How it plays

Each server runs one camp. The first player to join is its director; later joiners are visitors, who can walk around and watch but cannot buy (until teams arrive). When the director leaves, the earliest visitor takes over and runs the camp from their own save.

Campers arrive (paying a fee) up to cabin capacity, pay tuition while they stay, and walk between activities to keep their fun, food and rest up. A camper whose need runs out, or who wanders off, goes missing: a red **!** marks them on the hillside around the camp and the camper list flags them, and the director walks over and holds **Bring back**. Missing campers cost stars; the star rating sets how fast campers arrive and how much they pay. Spend on cabins, activities and counselors (each watches 3 campers so they don't go missing) at the pads by the spawn or in the **Shop**. **New Season** resets the camp for a permanent +50% income per season.

## The world

Nothing is hand-placed: the server builds the world at start (`src/server/CampBuilder.luau`) and prints `[World] built in … s`.

- **Terrain**: `Shared.Heightmap` is the one height function, with a flat bench for the camp at the origin, a bowl rising to a mountain rim and a lake towards -Z. `TerrainBuilder` writes it to Terrain.
- **Sites**: every position in the camp (gate, spawn, pads, activities, cabins, fields, waterfront) is in `Shared.Sites`, and things stand on the ground through `CampBuilder.ground(site)`.
- **Scenery**: trees and rocks scatter over the slopes from the mesh IDs in `Shared.WorldArt`. To add one, generate a mesh in Studio with the prompt `WorldArt.prompt(subject)` gives (subjects in `WorldArt.SUBJECTS`) and paste the returned ID into `WorldArt.TREES` or `WorldArt.ROCKS`. Empty lists place nothing.
- **Sky**: `Sky.luau` sets the time of day, mountain haze and colour grading.

Two settings live in the place, not the code: **Lighting → Technology** is `Future` (scripts can't set it), and **Workspace → StreamingEnabled** stays on.

## Set up (Windows, once)

1. Install [Rokit](https://github.com/rojo-rbx/rokit), then in this folder run `rokit install`. It installs the pinned Rojo, Lune, StyLua and selene.
2. Install [just](https://github.com/casey/just) (`winget install Casey.Just`).
3. Install the Rojo Studio plugin: `rojo plugin install`.

## Work on it

- `just serve`, then in Studio open the Rojo plugin and click **Connect**. Edits to `src/` sync live.
- `just check` runs everything CI runs: format check, lint, tests and a place build.
- No toolchain? Each CI run uploads `place.rbxl` as an artifact. Download it and open it in Studio.

## Publish

In Studio: **File → Publish to Roblox**. For DataStores to work in Studio playtests, turn on **Game Settings → Security → Enable Studio Access to API Services**.

## Monetization

Game passes and developer products are created on the [Creator Dashboard](https://create.roblox.com/dashboard/creations); their IDs go in `src/shared/Products.luau`. An ID of `0` means "not created yet" and its button is hidden.

| Key | Kind | What it does |
|---|---|---|
| `cash2x` | Game pass | Doubles all income |
| `headCounselor` | Game pass | One extra counselor, and a beam pointing at the nearest missing camper |
| `cashPack` | Developer product | Cash equal to 10 minutes of current income (at least $250) |

Set the place's **Max Players** to 60 (one camp: a director plus visitors) in Game Settings.
