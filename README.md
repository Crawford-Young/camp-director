# camp-director

A Roblox tycoon where you run a summer camp and keep track of the campers. Written as files and synced into Studio with [Rojo](https://rojo.space).

## How it plays

Each player gets one of six camp plots. Campers arrive (paying a fee) up to cabin capacity, pay tuition while they stay, and walk between activities to keep their fun, food and rest up. A camper whose need runs out, or who wanders off, goes missing: a red **!** marks them in the woods and the camper list flags them, and you walk over and hold **Bring back**. Missing campers cost stars; the star rating sets how fast campers arrive and how much they pay. Spend on cabins, activities and counselors (each watches 3 campers so they don't go missing) at the pads by the gate or in the **Shop**. **New Season** resets the camp for a permanent +50% income per season.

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

Set the place's **Max Players** to 6 (one per plot) in Game Settings.
