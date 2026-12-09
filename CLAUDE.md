# camp-director

Roblox camp-director tycoon: run a summer camp, keep track of the campers, upgrade to earn more. Stack rules: `~/code/roblox/CLAUDE.md` (in cloud sessions, the generated root CLAUDE.md).

## Layout

| Path | Becomes in Roblox | Holds |
|---|---|---|
| `src/shared/` | `ReplicatedStorage.Shared` | Pure ModuleScripts: game math, no Roblox services, Lune-tested |
| `src/server/` | `ServerScriptService.Server` | Server glue: players, remotes, DataStores, receipts |
| `src/client/` | `StarterPlayer.StarterPlayerScripts.Client` | The HUD LocalScript: displays server state, asks the server to act |
| `tests/` | not synced | `*.spec.luau` run by `lune run tests/run` (tiny harness in `tests/harness.luau`) |

A new top-level folder needs a mapping in `default.project.json`.

## Gates

`just check`. In cloud sessions `selene` is blocked until `setup.rbxcdn.com` and `clientsettingscdn.roblox.com` are allowed (it downloads the Roblox API dump); report it as blocked, CI runs it.
