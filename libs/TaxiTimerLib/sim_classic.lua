local MAJOR, MINOR = "TaxiTimerLib-1.0", 3
local lib = LibStub(MAJOR, true)
if not lib then return end

local sim = {} ---@class TaxiTimerLib-1.0_Sim

-- What the flights of this game were measured to do, on top of the taxi data. Each game has its own file.
-- Speeds are the round numbers the game appears to use, what is flown is slightly faster (40 is 40.33).
-- `scripts/analyze.lua` reads and writes these tables, so they keep their names and layout.

-- The game this file is for.
sim.FLAVOR = lib.FLAVOR.classic

-- If the stretch where the paths in and out of a taxi node run alongside each other is skipped when flying past it.
sim.SKIP_RETRACED = false

-- The speed of each taxi map, 30 where not listed.
sim.AREA_SPEEDS = {
}

-- The taxi map of a game map. A flight that crosses to one goes by its speed and spacing there, not by those it began with.
sim.MAP_AREAS = {
}

-- What the yards of a flight are multiplied by on taxi maps that give no positions (instances), so it takes as long as recorded.
sim.AREA_DISTANCE_SCALE = {
}

-- Taxi nodes that are flown into and back out of when passed, whatever `SKIP_RETRACED` says.
sim.RETRACE_EXCEPTIONS = {
}

-- Corners that are flown another way than the rules of the simulation give.
-- `[node] = { [from] = { [to] = { last, first } } }`: the last point flown of the path arriving and the first of the path leaving.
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

-- The point of the path arriving that the bar shows a passed taxi node at, where it is not the last point flown.
-- `[node] = { [from] = { [to] = point } }`, or `[node] = { [from] = point }` for every `to`. The flight takes as long.
sim.NODE_STOPS = {
}

-- Seconds added to when the bar shows a passed taxi node, where the stop can still be asked for later (never past landing there).
-- `[node] = { [from] = { [to] = seconds } }`, or `[node] = { [from] = seconds }` for every `to`. The flight takes as long.
sim.NODE_STOP_OFFSETS = {
}

-- Spells that multiply the speed of the flight path mount for a player that knows them.
sim.SPEED_MODIFIERS = {
}

-- Taxi nodes whose mount flies at another speed than the taxi map: the whole flight from it is flown at that speed.
-- `PATH_SPEEDS`, `AREA_RAMPS` and `AREA_SPACING` still apply.
sim.NODE_SPEEDS = {
}

-- Paths a flight flies on from at this share of its speeds. A flight that ends on the path is not changed.
---@type table<number, number>
sim.PATH_SHARES = {
}

-- Taxi maps where the stopwatch keeps the estimate and is not adjusted while we fly.
sim.AREA_FIXED_TIME = {
}

-- The speeds of the first points after taking off and of the last points before landing, one per point.
-- Paths in `PATH_SPEEDS` or `PATH_RAMPS` have their own.
---@type table<number, TaxiTimerLib-1.0_TaxiAreaRamp>
sim.AREA_RAMPS = {
}

-- Taxi maps that fly slower where the points are close: `{ yards, speed }` in rising order, a stretch shorter than the yards is flown at the speed.
-- Fitted to the recorded flights. Not for stretches with a speed from `PATH_SPEEDS` or `AREA_RAMPS`.
sim.AREA_SPACING = {
}

-- Isolated networks (`taxinetworks` in the db file) that are flown by their own rules, by network.
-- A network with a speed here uses these three tables in place of `AREA_SPEEDS`, `AREA_RAMPS` and `AREA_SPACING`.
sim.NETWORK_SPEEDS = {
}

---@type table<number, TaxiTimerLib-1.0_TaxiAreaRamp>
sim.NETWORK_RAMPS = {
}

---@type table<number, number[][]>
sim.NETWORK_SPACING = {
}

-- `[pathId] = { [point] = speed }`: the speed flown from that point until a later one changes it, wherever the path is flown.
-- Up to the first point with a speed the path is flown as one without any.
sim.PATH_SPEEDS = {
}

-- `[pathId] = { takeoff = { speeds }, landing = { speeds } }`: the `AREA_RAMPS` of one path, only where a flight begins or ends on it.
---@type table<number, TaxiTimerLib-1.0_PathRamp>
sim.PATH_RAMPS = {
}

---@diagnostic expect-next-line: deprecated
lib.SetSimulation(sim, MINOR)
