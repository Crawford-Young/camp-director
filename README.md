# camp-director

A Roblox tycoon where you run a summer camp and keep track of the campers. Written as files and synced into Studio with [Rojo](https://rojo.space).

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

Game passes and developer products are created on the [Creator Dashboard](https://create.roblox.com/dashboard/creations); their IDs go in `src/shared/Products.luau` (added with the first playable). An ID of `0` means "not created yet" and is skipped.
