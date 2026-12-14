local MAJOR, MINOR = "TaxiTimerLib-1.0", 2
local lib = LibStub(MAJOR, true)
if not lib then return end

local sim = {} ---@class TaxiTimerLib-1.0_Sim

-- What the flights of this game were measured to do, on top of what the taxi data says. Each game has a file like this of its own, as the flights of one do not have to fly like those of another.
-- The speeds are the round numbers the game appears to use, what is flown is slightly faster (40 is flown at 40.33).
-- Record flights and run `scripts/analyze.lua` to see what to add, change or remove here. It reads these tables, so they need to keep their names and layout.

-- The game the `sim_` file that was loaded is for.
sim.FLAVOR = lib.FLAVOR.classic

-- If the stretch where the path arriving at a taxi node and the path leaving it run alongside each other is skipped when flying past the node (like Ironforge between Kharanos and Menethil Harbor).
sim.SKIP_RETRACED = false

-- The speed of each taxi map. The taxi maps not listed fly at 30.
sim.AREA_SPEEDS = {
}

-- How much longer (or shorter) than the points say the flights of a taxi map are, for the maps where the game gives no positions (instances) to tell that from.
-- The yards of the flight are multiplied by it, so the flights take as long as the recorded ones. The taxi maps not listed are flown as far as the points say.
sim.AREA_DISTANCE_SCALE = {
}

-- Taxi nodes where the game flies into the node and back out when passing through it, whole paths, however much the paths in and out run alongside each other (see `SKIP_RETRACED`).
sim.RETRACE_EXCEPTIONS = {
}

-- How the game flies past a taxi node where it was seen to do it another way than the rules of the simulation give.
-- `[node] = { [from] = { [to] = { last, first } } }` when flying from the taxi node `from` past `node` to the taxi node `to`:
-- `last` is the last point that is flown of the path arriving at `node`, and `first` the first point that is flown of the path leaving it.
sim.NODE_JOINS = {
	[6] = { -- Ironforge, Dun Morogh
		[7] = { [606] = { 17, 16 } }, -- Menethil Harbor, Wetlands > Sandy Beach, Vashj'ir
	},
	[7] = { -- Menethil Harbor, Wetlands
		[551] = { [6] = { 20, 1 } }, -- Whelgar's Retreat, Wetlands > Ironforge, Dun Morogh
	},
	[25] = { -- The Crossroads, Northern Barrens
		[22] = { [354] = { 14, 1 } }, -- Thunder Bluff, Mulgore > The Mor'Shan Ramparts, Ashenvale
	},
	[26] = { -- Lor'danel, Darkshore
		[27] = { [49] = { 14, 1 } }, -- Rut'theran Village, Teldrassil > Moonglade
	},
	[61] = { -- Splintertree Post, Ashenvale
		[166] = { [354] = { 22, 5 } }, -- Emerald Sanctuary, Felwood > The Mor'Shan Ramparts, Ashenvale
		[354] = { [166] = { 17, 5 } }, -- The Mor'Shan Ramparts, Ashenvale > Emerald Sanctuary, Felwood
	},
	[72] = { -- Cenarion Hold, Silithus
		[386] = { [653] = { 22, 2 } }, -- Mossy Pile, Un'Goro Crater > Oasis of Vir'sar, Uldum
	},
	[73] = { -- Cenarion Hold, Silithus
		[41] = { [653] = { 20, 2 } }, -- Feathermoon, Feralas > Oasis of Vir'sar, Uldum
		[386] = { [41] = { 21, 2 } }, -- Mossy Pile, Un'Goro Crater > Feathermoon, Feralas
		[653] = { [41] = { 19, 2 }, [386] = { 19, 2 } }, -- Oasis of Vir'sar, Uldum > Feathermoon, Feralas; Mossy Pile, Un'Goro Crater
	},
	[166] = { -- Emerald Sanctuary, Felwood
		[61] = { [594] = { 30, 1 } }, -- Splintertree Post, Ashenvale > Whisperwind Grove, Felwood
		[594] = { [61] = { 33, 1 } }, -- Whisperwind Grove, Felwood > Splintertree Post, Ashenvale
	},
	[244] = { -- Wintergarde Keep, Dragonblight
		[336] = { [247] = { 23, 4 } }, -- Windrunner's Overlook, Crystalsong Forest > Stars' Rest, Dragonblight
	},
	[303] = { -- Valiance Landing Camp, Wintergrasp
		[247] = { [325] = { 27, 1 } }, -- Stars' Rest, Dragonblight > Death's Rise, Icecrown
		[325] = { [247] = { 37, 1 }, [251] = { 37, 1 } }, -- Death's Rise, Icecrown > Stars' Rest, Dragonblight; Fordragon Hold, Dragonblight
	},
	[304] = { -- The Argent Stand, Zul'Drak
		[307] = { [305] = { 15, 2 } }, -- Zim'Torga, Zul'Drak > Ebon Watch, Zul'Drak
	},
	[354] = { -- The Mor'Shan Ramparts, Ashenvale
		[25] = { [61] = { 16, 1 } }, -- The Crossroads, Northern Barrens > Splintertree Post, Ashenvale
		[61] = { [25] = { 19, 1 }, [458] = { 19, 1 } }, -- Splintertree Post, Ashenvale > The Crossroads, Northern Barrens; Nozzlepot's Outpost, Northern Barrens
	},
	[386] = { -- Mossy Pile, Un'Goro Crater
		[73] = { [79] = { 22, 1 } }, -- Cenarion Hold, Silithus > Marshal's Stand, Un'Goro Crater
		[79] = { [72] = { 15, 1 }, [73] = { 15, 1 } }, -- Marshal's Stand, Un'Goro Crater > Cenarion Hold, Silithus; Cenarion Hold, Silithus
	},
	[391] = { -- Desolation Hold, Southern Barrens
		[77] = { [42] = { 11, 6 } }, -- Vendetta Point, Southern Barrens > Camp Mojache, Feralas
	},
	[594] = { -- Whisperwind Grove, Felwood
		[166] = { [597] = { 30, 1 } }, -- Emerald Sanctuary, Felwood > Irontree Clearing, Felwood
		[597] = { [166] = { 14, 2 } }, -- Irontree Clearing, Felwood > Emerald Sanctuary, Felwood
	},
	[597] = { -- Irontree Clearing, Felwood
		[69] = { [594] = { 21, 7 } }, -- Moonglade > Whisperwind Grove, Felwood
		[594] = { [69] = { 9, 6 } }, -- Whisperwind Grove, Felwood > Moonglade
	},
	[966] = { -- Paw'Don Village, Jade Forest
		[972] = { [1057] = { 16, 2 } }, -- Pearlfin Village, Jade Forest > Shrine of Seven Stars, Vale of Eternal Blossoms
		[986] = { [972] = { 9, 2 } }, -- Zhu's Watch, Krasarang Wilds > Pearlfin Village, Jade Forest
	},
	[984] = { -- Pang's Stead, Valley of the Four Winds
		[986] = { [1052] = { 13, 1 } }, -- Zhu's Watch, Krasarang Wilds > Grassy Cline, Valley of the Four Winds
	},
}

-- Where the bar shows a taxi node that is flown past, where it was seen to be another place than the last point that is flown of the path arriving (which `NODE_JOINS` and the rules above give), as it is where the route divides to cut the corner there.
-- `[node] = { [from] = { [to] = point } }` when flying from the taxi node `from` past `node` to the taxi node `to`: `point` is the last point of the path arriving at `node` that the taxi node is shown at.
-- `[node] = { [from] = point }` is for every taxi node it goes on to, where the flights to more than one of them show the same place (the route divides in one place on the way, which all of them fly).
-- This only moves where the taxi node is on the timeline, how long the flight takes is the same.
sim.NODE_STOPS = {
}

-- Where the stop of a taxi node that is flown past was seen to still be possible to ask for, later than the last point that is flown of the path arriving (which `NODE_JOINS` and `NODE_STOPS` give), as the flight cuts the corner there.
-- `[node] = { [from] = { [to] = seconds } }`, or `[node] = { [from] = seconds }` for all of the taxi nodes it goes on to, when flying from the taxi node `from` past `node` to the taxi node `to`.
-- The seconds are added to when the bar shows the taxi node, never past landing there. This only moves the taxi node on the timeline, how long the flight takes is the same.
sim.NODE_STOP_OFFSETS = {
}

-- Spells that make the flight path mount fly faster or slower, the speeds of the flight are multiplied by `multiplier` for a player that knows the spell (so it is not part of the speeds below).
-- The addon checks if the spell is known as the flight is estimated, and the flight records the multiplier it used.
sim.SPEED_MODIFIERS = {
}

-- Taxi nodes whose mount flies at another speed than the others of the taxi map. The whole flight is flown at that speed when it starts at the node, also the hops after the first.
-- Paths in `PATH_SPEEDS` and the speeds of `AREA_RAMPS` and `AREA_SPACING` still have their own speeds.
sim.NODE_SPEEDS = {
}

-- Paths that change how fast the rest of the flight is flown: a flight that flies on from one flies everything after it at this share of the speeds it would have.
-- A flight that ends on the path is not changed.
---@type table<number, number>
sim.PATH_SHARES = {
}

-- Taxi maps where the stopwatch keeps the estimate and is not adjusted while we fly.
sim.AREA_FIXED_TIME = {
}

-- Taxi maps where flights speed up after taking off and slow down before landing.
-- The takeoff speeds are flown from the first points of the flight, one per point. The landing speeds are flown from the last points before the destination, one per point, the last being the point before the destination.
-- Paths in `PATH_SPEEDS` have their own speeds and do not use these.
---@type table<number, TaxiTimerLib-1.0_TaxiAreaRamp>
sim.AREA_RAMPS = {
}

-- Taxi maps where the flight is slower the closer the points are to each other, as `{ yards, speed }` in rising order: a stretch between two points shorter than the yards is flown at the speed.
-- This is what fits the recorded flights best, the game does not tell us why it flies slower there.
-- Stretches with a speed from `PATH_SPEEDS` or `AREA_RAMPS` do not use these.
sim.AREA_SPACING = {
}

-- Networks that are flown by speeds of their own, by the network (`taxinetworks` in the db file: taxi nodes no path leads from to the rest of their continent).
-- A flight from a taxi node of a network that has a speed here goes by these three tables in place of `AREA_SPEEDS`, `AREA_RAMPS` and `AREA_SPACING`, each is like the one it stands in for.
sim.NETWORK_SPEEDS = {
}

---@type table<number, TaxiTimerLib-1.0_TaxiAreaRamp>
sim.NETWORK_RAMPS = {
}

---@type table<number, number[][]>
sim.NETWORK_SPACING = {
}

-- Paths that change the flight speed as they pass their points, as `[pathId] = { [point index] = speed }`. The speed is flown from that point until a later point of the path changes it.
-- These speeds are not part of the client data, so they come from recorded flights. Up to the first point with a speed the path is flown as one without any.
sim.PATH_SPEEDS = {
}

-- The speeds a path is flown at when the flight takes off on it or lands on it, as `[pathId] = { takeoff = { speed of each point }, landing = { speed of each point } }`. They are the speeds of `AREA_RAMPS` for the path: the ramps of the taxi map are not used at the end of the flight where the path has its own.
-- A flight that passes through a taxi node does not take off or land there, it keeps its speed, so these are only used where the flight begins or ends. `PATH_SPEEDS` are used wherever the path is flown.
-- These speeds are not part of the client data, so they come from recorded flights.
---@type table<number, TaxiTimerLib-1.0_PathRamp>
sim.PATH_RAMPS = {
}

---@diagnostic expect-next-line: deprecated
lib.SetSimulation(sim, MINOR)
