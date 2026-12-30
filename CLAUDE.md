# camp-director

Roblox camp-director tycoon: run a summer camp, keep track of the campers, upgrade to earn more. Stack rules: `~/code/roblox/CLAUDE.md` (in cloud sessions, the generated root CLAUDE.md).

## Layout

| Path | Becomes in Roblox | Holds |
|---|---|---|
| `src/shared/` | `ReplicatedStorage.Shared` | Pure ModuleScripts: game math and the world's shape (`Scale`, `Sites`, `Heightmap`, `Boundary`, `Paths`, `Treads`, `Routes`, `Patrol`, `Looks`, `Outfits`, `MissingRules`, `HidingSpots`, `Fights`, `Greybox`, `Props`, `Furniture`, `Waterfront`, `BlobPhysics`, `ToyMotion`, `ToyTrip`, `Spots`, `CampDay`, `Timetable`, `Skies`, `Sounds`, `HudLayout`, `Lots`, `Seasons`, `Team`, `Speed`, `Pacing`, `TestChecks`, `ArrivalQueue`, `Cars`, `Entrance`, `Decor`, `Scatter`, `WorldArt`; one line each in README, The world), no Roblox services, Lune-tested |
| `src/server/` | `ServerScriptService.Server` | Server glue: the world build (`CampBuilder` → `TerrainBuilder`, `Sky`, `Scenery`, `Furnishings`, `Art`), the camp day (`DayClock` → `Sky`, `Audio`), the water blob that launches players (`BlobService`), camper and counselor character rigs (`Rigs`), the cars (`CarModels`), players, remotes, DataStores, receipts, the Studio test panel (`TestPanel`) |
| `src/client/` | `StarterPlayer.StarterPlayerScripts.Client` | The HUD LocalScript: displays server state, asks the server to act; `BlobClient` moves the player's own character when the blob launches it; `TestPanel` draws the Studio test panel |
| `tests/` | not synced | `*.spec.luau` run by `lune run tests/run` (tiny harness in `tests/harness.luau`); `whole-camp.spec.luau`, `camp-rules.spec.luau`, `blob-launch.spec.luau`, `camp-sounds.spec.luau`, `server-trust.spec.luau`, `head-counselor.spec.luau`, `test-panel.spec.luau`, `seasons-shown.spec.luau`, `placement.spec.luau`, `terrain-refill.spec.luau`, `outfit-preview.spec.luau` and `look.spec.luau` play the real server code on the engine stand-ins in `roblox.luau` (README, Work on it; for `look.spec`, See the camp without Studio); `bots/` plays six seasons on them for pacing (`just season-bots`, not part of `just check`) |
| `tools/look/` | not synced | Dev tool: draws the camp the server builds as an offline page and pictures, without Studio (README, See the camp without Studio) |

A new top-level folder that goes into the place needs a mapping in `default.project.json`.

The world is code-built at server start from the transcribed valley dataset, every position from `Shared.Sites` placed with `CampBuilder.ground()`; purchasable sites start as lots (`Shared.Lots`). Tree/rock meshes are in `WorldArt.NATURE`, with `WorldArt.TREES`/`ROCKS` as stand-ins (see README, The world). `Lighting.Technology` (`Future`) is set in the place because scripts can't set it, and StreamingEnabled stays on.

## Gates

`just check`. In cloud sessions `selene` is blocked until `setup.rbxcdn.com` and `clientsettingscdn.roblox.com` are allowed (it downloads the Roblox API dump); report it as blocked, CI runs it.
