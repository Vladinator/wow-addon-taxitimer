# Scripts

Tools for building the taxi database and for keeping the flight simulation in line with the game. They need Lua 5.1 or later.

| File | Purpose |
| --- | --- |
| `analyze.lua` | Compares recorded flights to the simulation and updates the `libs/TaxiTimerLib/sim_<game>.lua` files. |
| `launcher.lua` | Generates the `libs/TaxiTimerLib/db_<game>.lua` files (and svg maps) from the csv files. |
| `update_csv.lua` | Updates the csv files from the newest game build in the dbc archive. |
| `src/` | What the scripts are made of, nothing in it is run directly. |
| `tests/` | The tests, run with `tests/run.lua`. |
| `data/csv_<game>/` | The taxi data of each game, as the game dumps it. |
| `data/svg_<game>/` | The svg maps `launcher.lua` makes, not kept in git. |
| `data/recordings.lua` | Every flight that was recorded. Written by `analyze.lua`. |
| `data/recordings_gossip.lua` | The same for gossip flights. |
| `data/baseline.lua` | How far off the simulation was for each flight when it was accepted, for `--check`. |
| `data/todo.lua` | What the last `--apply` was waiting for a flight on. |

## After flying

Record with `/taxitimer record` in the game, fly, then log out or reload (the newest 200 flights are kept). Then:

```
lua scripts/analyze.lua --wow="<World of Warcraft folder>" --routine
```

It adds the new flights to `recordings.lua` (never twice), writes what they change to the sim files, checks that no flight got worse, and lists the routes worth flying next. Wipe the records in the game afterwards with `/taxitimer wipe`, as they cost loading time and memory.

Without recording, the addon still collects a few flights worth a look (`/taxitimer collect`, on by default): the ones 5 sec or 2% off, unknown routes, stops that were asked for and unknown gossip flights. A player can send their SavedVariables file and it is read like any other.

## analyze.lua

```
lua scripts/analyze.lua [SavedVariables/TaxiTimer.lua] [options]
```

Without options it analyzes every flight in `recordings.lua` and prints how far off the simulation is and what to change in the sim file.

Where the flights come from:

| Option | What it does |
| --- | --- |
| `--wow=FOLDER` | Take the flights of every game and account in the World of Warcraft folder. |
| `--archive=FILE` | Keep the flights in this file instead of `data/recordings.lua`. |
| `--no-archive` | Only look at the SavedVariables file, and keep nothing. |
| `--only=NAME` | Only the flights of this game (`mainline`, `forever`, `classic`, `vanilla`). The other games keep their baseline and sim files. |
| `--keep-old` | Also use flights from before a game build changed their route or map. |

Changing the sim files:

| Option | What it does |
| --- | --- |
| `--routine` | `--apply`, then `--check` (the baseline is updated when nothing is worse), a brief audit and the to-do list. |
| `--apply` | Write the suggested changes and analyze again until nothing is left. Unsure ones are shown, not written. |
| `--prune[=MAP]` | Suggest taking out the `PATH_SPEEDS` and `PATH_RAMPS` entries the flights do not need. Run the analysis again after it. |
| `--todo-all` | Also list what is left that is about less than 3 seconds. |
| `--sim=FILE` | Use this sim file instead of the one of the addon, to try things on a copy. |
| `--client=NAME` | Use the data of this game instead of the one the flight was recorded on. |
| `--no-suggest` | Do not show the suggested changes. |

Checking:

| Option | What it does |
| --- | --- |
| `--check` | Compare the simulation to the baseline. Fails (exit code 1) when a flight got worse, or a taxi node along the way moved away from where the flight was. |
| `--tolerance=S` | The seconds a flight can get worse by (default 1). |
| `--update-baseline` | Make what the simulation does now the baseline. |
| `--baseline=FILE` | Keep the baseline in this file instead of `data/baseline.lua`. |
| `--audit` | Make the sim entries again from the flights alone, in a copy, and list the ones that differ. Takes half an hour. For changes to the analysis, not for new flights. |

Looking at flights:

| Option | What it does |
| --- | --- |
| `--flight=N` / `--all` | The details of flight N (can be repeated), or of every flight. |
| `--worst=SECONDS` | How far off a flight must be to be listed with its cause (default 5). |
| `--coverage` | How much of each map has been flown, and the maps without flights. |
| `--paths=TEXT` | The paths that leave the taxi nodes with TEXT in their name, and how many flights flew them. |
| `--speeds` | The speed each path was flown at from each of its points. |
| `--joins` | Every taxi node that was flown past, with the points flown there. |
| `--checkpoints` | When the simulation reaches each passed taxi node against when the flight was there. |
| `--early` | The flights that asked to land early: when, where they landed and how long they went on for. |
| `--mapchanges` | Where flights went from one map to another, and whether the library flies or jumps it. |
| `--route=IDS` | What the simulation gives for a route (taxi node ids, like `2,6,8`), flown or not. |
| `--compare=N,M` | How far apart two flights were at the same seconds after take off. |
| `--near=YARDS` / `--far=YARDS` | How close a point must be passed to count as flown (25), and how far to count as not flown (60). |

What happens without an option for it:

- **Other games.** Joins and stops written for one game are also written for the others where the paths have the same points, unless that game's own flights flew there. `vanilla` mostly shares its paths with `forever`, `classic` mostly does not.
- **Early landings.** A flight that landed early at a taxi node of its route also counts as a flight of the route up to there.
- **Gossip flights.** They are matched to the taxi nodes near where they started and ended. With `--apply` the clear ones are written to `GossipToFlightDB` in `core.lua`.

## update_csv.lua

```
lua scripts/update_csv.lua [--apply] [game ...]
```

Compares the csv files with the newest of [wow-dbc-archive](https://github.com/Vladinator/wow-dbc-archive) (needs curl) and lists what is new, gone or changed. `--apply` writes them; then run `launcher.lua`. Rows that did not change keep their text. A game whose files differ by more than a fifth is left alone, as they are likely another game's.

## launcher.lua

```
lua scripts/launcher.lua [options] [game ...]
```

Without a game, all four are generated.

| Option | What it does |
| --- | --- |
| `--no-svg` | Only generate the db files. |
| `--out=FOLDER` | Write to this folder instead of `libs/TaxiTimerLib` (db files) and `data` (svg maps). |

## Isolated networks

Some taxi nodes are a network of their own, with no path to the rest of their map (the Great Eagles of the hunters, the ferries of Kul Tiras), and are often flown by other rules than their taxi map.

- `launcher.lua` lists them in the db file as `db.taxinetworks`: three or more shown taxi nodes beside a larger network on the same map that shares a faction.
- The sim files have `NETWORK_SPEEDS`, `NETWORK_RAMPS` and `NETWORK_SPACING` for them. A network with a speed is flown by these, one without by its taxi map.
- `analyze.lua` gives a network its own entries once two of its routes are recorded and they fit a second better. They apply to the routes that are not recorded too.

## Flights that cross to another taxi map

A flight that leaves the map it began on (out of Zaralek Cavern to the Dragon Isles, or in) flies each map by that map's own taxi map: its speed, its slowdown between close points, and its landing.

- The sim files say which taxi map a game map belongs to in `MAP_AREAS`. A map that is not listed is flown by what the flight began with.
- `analyze.lua` fills it in from the recordings: two maps a flight crosses between, where the flights that begin on each are of different taxi maps.
- A flight on the mount of its taxi node (`NODE_SPEEDS`) or in an isolated network keeps what it began with.

## After a change to the code

```
lua scripts/tests/run.lua
lua scripts/analyze.lua --check
```

The first runs the addon and the analysis against a stand-in for the game. The second replays every recorded flight and compares it to the baseline. Both fail with exit code 1 and say what. Once a change is looked into and good, `--update-baseline` accepts it.

## Speed-ups to consider later

A pass with suggestions takes about 80 sec for 1062 flights, and `--routine` and `--audit` run several.

- **Run the games of the audit side by side.** They are separate child runs that wait for each other. Small change, modest gain (retail is most of it).
- **Only test a change on the flights it touches.** Most of a pass replays every flight along the simulated route for each change that is tried, though only flights on its paths can differ. This is what stops the time growing with all recordings; a larger change to `analysis/suggest/`.
- **Comparing flight tracks at a taxi node** (`analysis/diverge.lua`) is remembered per run but still grows with the square of the flights there. A grid of the samples would make it linear.
