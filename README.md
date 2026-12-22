# camp-director

A Roblox tycoon where you run a summer camp and keep track of the campers. Written as files and synced into Studio with [Rojo](https://rojo.space).

## How it plays

Each server runs one camp. The first player to join is its director; later joiners are visitors, who can walk around and watch but cannot buy (until teams arrive). When the director leaves, the earliest visitor takes over and runs the camp from their own save.

Campers arrive (paying a fee) up to cabin capacity, pay tuition while they stay, and walk between activities to keep their fun, food and rest up. A camper whose need runs out, or who wanders off, slips away towards the woods looking like any other walker; the director who catches one on the way holds **Call back**. Once past the fence the camper is missing: a red **!** marks them on the hillside around the camp and the camper list flags them, and the director walks over and holds **Bring back**. Campers whose needs go unmet, above all one nothing in camp fills, turn grumpy, faster with no counselor watching, and two angry ones near each other fight: a **Fight!** sign and a dust cloud mark it from across the camp, nearby campers gather to watch and the nearest counselor heads over; any player in the camp holds **Break up** at it, and both campers cool off at the camp office. A fight left alone costs stars, then one camper storms off towards the fence. The camper list shows each camper's mood and lists fights after the missing. Missing campers cost stars; the star rating sets how fast campers arrive and how much they pay. Spend on cabins, activities and counselors (each watches 3 campers so they don't go missing) at the buy pads (a building's at its lot, the next cabin's at its door, the counselor's and the New Season's by the spawn) or in the **Shop**. The camp opens in six seasons: only the current season's lots show (a later season's ground shows nothing) and can be bought. **New Season** needs its cash and every building of the season bought; it resets the camp to its starting buildings for a permanent +80% income per season and opens the next season's lots (after the sixth, income only). The New Season pad and the Shop say what is still to buy and what the next season opens. The high dive, water blob and waterslide are built when bought, but campers do not visit them yet: their decks are across open water from the trails.

The Shop's **Counselor outfits** section dresses every counselor (hired later too) in one outfit the director picks, shown on a preview rig before buying: Classic Green is free, two are bought with cash, one is earned by reaching its season and two are Robux game passes (hidden until created, and not for sale until Roblox has said the player doesn't own them). Each shows its price; an owned outfit is worn with **Wear**, and outfits survive a new season and a rejoin. They change looks only.

## The world

Nothing is hand-placed: the server builds the world at start (`src/server/CampBuilder.luau`) and prints `[World] built in … s`.

The layout is the transcribed valley dataset (`valley_sites.json`, embedded as literals in `Sites` and `Heightmap`; the path network is hand-authored in `Paths`). The pure modules in `src/shared/`:

- `Scale`: a person's scale in studs: doors, rooms, path widths, steps, the walk grade; the full camp (106 people) and what each site must hold, the mess hall sized from it.
- `Sites`: every site's id, dataset label and display name (what signs and labels show), position, pad height and size, and the door's facing.
- `Heightmap`: the one height function: terraced valley, flat pads and door aprons, path profiles, the lake and the creek. `TerrainBuilder` writes it to Terrain, with the path network painted into its topsoil.
- `Boundary`: the camp fence polygon.
- `Paths`: the trail network, hand-authored as waypoint polylines and built as one connected network from the drop-off: main street, the drive, the trails and stair flights, a door leg to every walk-in (lodge 2's and cabin 8's end in a flight to the next terrace); the flights are built as parts and every other leg is painted into the terrain: `surface`/`raster` name the kind over a point or every terrain column, `MATERIAL` the terrain material each kind paints (trails ground, streets cobblestone, the drive and road asphalt).
- `Routes`: the walk graph campers follow between their stops: the built network only, every stop on it (a walk-in's at its door leg's porch end, any other site's at the network point nearest its pad's middle), Dijkstra's shortest routes between stops, cached; `Routes.path` turns any walk (from a camper's spot to a target, through a site's stop when it has one) into the waypoints CampService steps campers and counselors along.
- `Patrol`: each counselor's beat, a cycle of the camp's open sites (the green, office, washhouse, owned activities, built cabins) it walks the trails round (CampService stands it 6 to 12 s at each); starts spread evenly round the cycle, counselors sharing a start go opposite ways.
- `Looks`: how campers and counselors look: skin, shirt and shorts colours and a body scale, from a camper's arrival order (5 skin tones, 8 camp-bright shirts so neighbours never match, kids at 0.72 to 0.82) or a counselor's index and the director's outfit (Classic Green, the counselor green and khaki shorts, by default; 0.95 tall; the head counselor a darker shade of the outfit's shirt).
- `Outfits`: the counselor outfit catalog in shop order (Classic Green free, Lifeguard $6,000 and Trail Guide $45,000 cash, Campfire Storyteller earned at season 3, Camp Chef and Head Counselor Gold Robux), what a profile owns, whether one may be bought (and why not) and which is worn (an unowned or unknown pick falls back to Classic Green); looks only, never income, supervision or patrols.
- `MissingRules`: when a camper slips away (unhappy and unsupervised, or the wander roll) and when one walking out counts as missing (more than 6 past the fence), supervision slots and rescue range; 10 hideouts 25 to 90 outside the fence and each camper's walk out to one (the trails while they stay in camp, then a dry exit route).
- `Fights`: each camper's mood, 0 to 1, separate from its needs. It rises 0.03 a second at an activity, a meal or asleep while no other need is under 30; each need under 30 takes 0.011 a second, or 0.025 when nothing in camp fills it; a counselor's watch adds 0.005, none takes 0.0075, and a fight within 24 takes 0.01. Two free campers under 0.4 within 6 of each other fight, the lowest combined mood first (ties to the lowest ids, no random roll), at most one fight per 16 campers; a fight costs 0.5 stars from 30 s and at 75 s the lower mood storms off towards the fence. A staff prompt, or a counselor 5 s within 16, breaks it up: both raised to 0.6, 45 s cooling off once at the camp office, then back with their needs topped up. The camper list's Happy / Okay / Grumpy / Angry / Fighting! / Cooling off.
- `Greybox`: part lists for walk-in buildings (a 4 x 4 window on a sill 4 up per 10 studs of each side wall, slid along the wall clear of furniture taller than the sill and walled up where there is no room to, none in the door wall, a lined ceiling and its warm ceiling lights), open pavilions and stair flights.
- `Props`: where each site's solid props (logs, stumps, posts, nets) stand; the campfire ring's log benches seat the full camp in rows round a clear middle, four walk-in gaps between them.
- `Furniture`: the furniture inside each walk-in shell, in the building's frame: the mess hall's picnic tables (18, 3 rows of 3 a side, 108 seats in a 59 x 45.8 hall) and counter, log double bunks in lodges (8 for 16: 3 a side wall, 2 on the back wall) and cabins (a double and a single on the back wall), the arts & crafts pavilion's 4 picnic tables seating 24, the snack shack's serving counter, the office's desk and three chairs, and the washhouse's stall partitions and sink counter; every seat and mattress a named spot.
- `Waterfront`: the H-dock, swim raft and canoe rack, the three-level high dive, the water blob and the waterslide, as boxes, stair flights, landing points and the chute's line, every piece keyed by its site (`partsOf`) so a bought one is built alone, where a camper walks on from the shore (`landing`) and the turns it takes along the deck from there (`turns`); 7 clear over every step and landing.
- `Spots`: where a camper stands at a site, from what is built there: behind the campfire ring's log rows facing the fire (none within the pit's radius + 4), beside the arts & crafts tables' benches, inside a walk-in shell in the aisles beside its furniture (clear of it by 1 and the walls by 2, each with the doorway and L it walks in by), spread over the courts and fields, behind the archery line, beside the hammocks, on the stargazing deck and on the waterfront's walking-level decks; 2.5 apart, dry unless on a deck, each raised floor's top (`Spots.floor`) for the walk's last hops, which site's floor is underfoot (`Spots.siteAt`), the way back off it (`Spots.wayOut`), a counselor's place by a fight there (`Spots.beside`) and whether a straight walk stays on open ground (`Spots.openHop`).
- `Lots`: which sites are purchasable (the waterfront's four included), and each empty lot's outline (none for a water lot) and for-sale sign (a water lot's on the shore by its gangway or stair foot, else the dry shore nearest it).
- `Seasons`: the six tiers of purchasable sites a season opens (season = rebirths + 1), what is open and next, the cabin slots a season allows, whether the current tier is all owned (a new season needs it), and the season plan text, site names and activity counts the server shows.
- `Pacing`: the pacing model `Economy.DEFAULT` is tuned with: a steady player (always buys the cheapest open thing it can afford, starts each season the moment it may) run through the six seasons on the real economy rules, campers arriving through `ArrivalQueue` (`CampService` still spawns them on a timer; the season times match to within a minute), staying as `CampService` lets them and holding their bed for the walk out, happiness 0.75 and nobody missing; it reports each season's minutes, rebuild time, longest wait between purchases and purchase count. On the current prices it plays the seasons in 35, 45, 47, 96, 180 and 244 min (10.8 h; 5.4 h with 2x Cash), no purchase more than 15 min away and each rebuild under 18% of its season. Counselors, rehired every season at wages scaled by the open cabin slots and the season bonus, are the main time sink; a camp hires only as many as watch every bed, the Head Counselor pass's counselor included.
- `Decor`: where the prop meshes stand: a for-sale sign by every lot facing its trail, the campfire, a bell post beside the mess hall door, a trail map at the drop-off and one at the terrace trail, lamp posts along main street, the drive and the trails to the lodges, the waterfront and the campfire ring (14 to 24, about 36 apart, at least 25), each 1 off every path, out of every building and porch and every waterfront part, on dry ground.
- `Scatter`, `WorldArt`: where trees and rocks go (4 clear of every site pad, waterfront part, prop and built path), and their mesh IDs; the picnic table, bunk and camp prop mesh IDs with their as-generated sizes (and each prop's scale).

A camp starts as the fixed camp (office, washhouse, the footbridge, stairs) plus the purchasable sites (activities, the fields and courts, the waterfront, lodges, cabins) its season has opened as empty lots (`Seasons`); a later season's site shows nothing at all, and buying an open one builds it. Things stand on the ground through `CampBuilder.ground(site)`.

- **Scenery**: trees and rocks scatter over the slopes from the mesh IDs in `Shared.WorldArt`. To add one, generate a mesh in Studio with the prompt `WorldArt.prompt(subject)` gives (subjects in `WorldArt.SUBJECTS`) and paste the returned ID into `WorldArt.TREES` or `WorldArt.ROCKS`. Empty lists place nothing.
- **Furnishings**: each building's furniture stands as boxes at once, with an invisible `Seat` on every seat and mattress spot; the picnic table and bunk meshes (`WorldArt.FURNITURE`) load once per server in their own thread and replace the boxes, scaled to the layout's footprint; a failed load keeps the boxes.
- **Campers and counselors**: `Rigs.luau` builds each as an R15 character rig in its `Looks` look (one rig per body scale, cloned and painted), its root anchored and stepped along the trails by CampService, playing the R15 walk while it walks; if rigs can't be built it warns once and falls back to block bodies. The client finds a camper by its invisible `Body` part.
- **Sky**: `Sky.luau` sets the time of day, mountain haze and colour grading.

Two settings live in the place, not the code: **Lighting → Technology** is `Future` (scripts can't set it), and **Workspace → StreamingEnabled** stays on.

## Set up (Windows, once)

1. Install [Rokit](https://github.com/rojo-rbx/rokit), then in this folder run `rokit install`. It installs the pinned Rojo, Lune, StyLua and selene.
2. Install [just](https://github.com/casey/just) (`winget install Casey.Just`).
3. Install the Rojo Studio plugin: `rojo plugin install`.

## Work on it

- `just serve`, then in Studio open the Rojo plugin and click **Connect**. Edits to `src/` sync live.
- To see a full camp in Studio, set the workspace attribute `DebugFullCamp` to true before **Play**: the director owns every cabin, counselor and activity with cash to spare. Studio only, never saved.
- To start at a later season in Studio, set the workspace attribute `DebugSeason` to a number (1 or more) before **Play**: the director's camp begins that season with only the starting buildings and starting cash, its tiers' lots open. Studio only, never saved; with `DebugFullCamp` too, the full camp at that season.
- To watch a camper slip away, during **Play** switch the command bar to the server and run `workspace.Camp.Campers.<Name>:SetAttribute("DebugWander", true)`: that camper walks out on the next tick, supervised or not (a rescued camper still walking back ignores it until it arrives). Studio only.
- To force a fight, during **Play** on the server run `workspace.Camp.Campers.<Name>:SetAttribute("DebugMood", 0)` on two campers standing within 6 studs of each other (not arriving, leaving or missing): on the next tick their mood is set and they start fighting. Studio only.
- `just check` runs everything CI runs: format check, lint, tests and a place build.
- No toolchain? Each CI run uploads `place.rbxl` as an artifact. Download it and open it in Studio.

## Publish

In Studio: **File → Publish to Roblox**. For DataStores to work in Studio playtests, turn on **Game Settings → Security → Enable Studio Access to API Services**.

## Monetization

Game passes and developer products are created on the [Creator Dashboard](https://create.roblox.com/dashboard/creations); their IDs go in `src/shared/Products.luau`. An ID of `0` means "not created yet" and its button is hidden. Pass ownership is checked when a player joins; a check that fails is tried again, a minute apart at most, until Roblox answers or the player leaves.

| Key | Kind | What it does |
|---|---|---|
| `cash2x` | Game pass | Doubles all income |
| `headCounselor` | Game pass | One extra counselor, and a beam pointing at the nearest missing camper |
| `cashPack` | Developer product | Cash equal to 10 minutes of current income (at least $250) |
| `outfitCampChef` | Game pass | The Camp Chef counselor outfit (`Shared.Outfits`), worn at once and kept for good; not created yet |
| `outfitHeadGold` | Game pass | The Head Counselor Gold counselor outfit, the same way; not created yet |

Set the place's **Max Players** to 60 (one camp: a director plus visitors) in Game Settings.
