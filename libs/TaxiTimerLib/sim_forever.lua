local MAJOR, MINOR = "TaxiTimerLib-1.0", 3
local lib = LibStub(MAJOR, true)
if not lib then return end

local sim = {} ---@class TaxiTimerLib-1.0_Sim

-- What the flights of this game were measured to do, on top of the taxi data. Each game has its own file.
-- Speeds are the round numbers the game appears to use, what is flown is slightly faster (40 is 40.33).
-- `scripts/analyze.lua` reads and writes these tables, so they keep their names and layout.

-- The game this file is for.
sim.FLAVOR = lib.FLAVOR.forever

-- If the stretch where the paths in and out of a taxi node run alongside each other is skipped when flying past it.
sim.SKIP_RETRACED = true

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
	[31] = true, -- Thalanaar, Feralas
}

-- Corners that are flown another way than the rules of the simulation give.
-- `[node] = { [from] = { [to] = { last, first } } }`: the last point flown of the path arriving and the first of the path leaving.
sim.NODE_JOINS = {
	[2] = { -- Stormwind, Elwynn
		[6] = { [4] = { 66, 6 }, [19] = { 66, 6 } }, -- Ironforge, Dun Morogh > Sentinel Hill, Westfall; Booty Bay, Stranglethorn
		[12] = { [6] = { 15, 6 } }, -- Darkshire, Duskwood > Ironforge, Dun Morogh
		[19] = { [6] = { 50, 6 } }, -- Booty Bay, Stranglethorn > Ironforge, Dun Morogh
	},
	[5] = { -- Lakeshire, Redridge
		[12] = { [71] = { 16, 1 }, [3276] = { 16, 2 } }, -- Darkshire, Duskwood > Morgan's Vigil, Burning Steppes; Farholde Keep, Riverglades
	},
	[6] = { -- Ironforge, Dun Morogh
		[2] = { [7] = { 45, 17 }, [8] = { 46, 16 }, [67] = { 46, 12 } }, -- Stormwind, Elwynn > Menethil Harbor, Wetlands; Thelsamar, Loch Modan; Light's Hope Chapel, Eastern Plaguelands
		[7] = { [2] = { 19, 17 } }, -- Menethil Harbor, Wetlands > Stormwind, Elwynn
		[74] = { [2] = { 13, 17 }, [67] = { 13, 12 } }, -- Thorium Point, Searing Gorge > Stormwind, Elwynn; Light's Hope Chapel, Eastern Plaguelands
	},
	[7] = { -- Menethil Harbor, Wetlands
		[14] = { [6] = { 14, 5 } }, -- Southshore, Hillsbrad > Ironforge, Dun Morogh
	},
	[8] = { -- Thelsamar, Loch Modan
		[6] = { [3276] = { 34, 2 } }, -- Ironforge, Dun Morogh > Farholde Keep, Riverglades
		[3276] = { [6] = { 39, 3 }, [7] = { 39, 4 } }, -- Farholde Keep, Riverglades > Ironforge, Dun Morogh; Menethil Harbor, Wetlands
	},
	[12] = { -- Darkshire, Duskwood
		[19] = { [45] = { 24, 7 } }, -- Booty Bay, Stranglethorn > Nethergarde Keep, Blasted Lands
		[45] = { [19] = { 18, 5 } }, -- Nethergarde Keep, Blasted Lands > Booty Bay, Stranglethorn
	},
	[16] = { -- Refuge Pointe, Arathi
		[14] = { [8] = { 13, 1 } }, -- Southshore, Hillsbrad > Thelsamar, Loch Modan
	},
	[26] = { -- Auberdine, Darkshore
		[27] = { [41] = { 14, 1 }, [49] = { 14, 1 } }, -- Rut'theran Village, Teldrassil > Feathermoon, Feralas; Moonglade
		[28] = { [27] = { 37, 2 } }, -- Astranaar, Ashenvale > Rut'theran Village, Teldrassil
		[32] = { [28] = { 120, 1 } }, -- Theramore, Dustwallow Marsh > Astranaar, Ashenvale
		[41] = { [27] = { 80, 1 } }, -- Feathermoon, Feralas > Rut'theran Village, Teldrassil
		[49] = { [37] = { 20, 1 } }, -- Moonglade > Nijel's Point, Desolace
	},
	[28] = { -- Astranaar, Ashenvale
		[64] = { [26] = { 34, 1 } }, -- Talrendis Point, Azshara > Auberdine, Darkshore
	},
	[31] = { -- Thalanaar, Feralas
		[32] = { [41] = { 27, 3 } }, -- Theramore, Dustwallow Marsh > Feathermoon, Feralas
		[41] = { [32] = { 28, 1 }, [39] = { 28, 1 } }, -- Feathermoon, Feralas > Theramore, Dustwallow Marsh; Gadgetzan, Tanaris
	},
	[32] = { -- Theramore, Dustwallow Marsh
		[31] = { [64] = { 26, 2 } }, -- Thalanaar, Feralas > Talrendis Point, Azshara
		[39] = { [64] = { 20, 3 } }, -- Gadgetzan, Tanaris > Talrendis Point, Azshara
		[80] = { [26] = { 13, 4 } }, -- Ratchet, The Barrens > Auberdine, Darkshore
	},
	[33] = { -- Stonetalon Peak, Stonetalon Mountains
		[28] = { [37] = { 24, 3 } }, -- Astranaar, Ashenvale > Nijel's Point, Desolace
	},
	[39] = { -- Gadgetzan, Tanaris
		[79] = { [31] = { 16, 1 } }, -- Marshal's Refuge, Un'Goro Crater > Thalanaar, Feralas
	},
	[41] = { -- Feathermoon, Feralas
		[26] = { [31] = { 68, 1 } }, -- Auberdine, Darkshore > Thalanaar, Feralas
	},
	[43] = { -- Aerie Peak, The Hinterlands
		[16] = { [66] = { 15, 4 } }, -- Refuge Pointe, Arathi > Chillwind Camp, Western Plaguelands
		[66] = { [16] = { 14, 4 } }, -- Chillwind Camp, Western Plaguelands > Refuge Pointe, Arathi
	},
	[49] = { -- Moonglade
		[26] = { [52] = { 23, 1 } }, -- Auberdine, Darkshore > Everlook, Winterspring
		[52] = { [26] = { 24, 1 } }, -- Everlook, Winterspring > Auberdine, Darkshore
	},
	[52] = { -- Everlook, Winterspring
		[49] = { [3242] = { 24, 3 } }, -- Moonglade > Tainted Foothills, Mount Hyjal
	},
	[64] = { -- Talrendis Point, Azshara
		[32] = { [28] = { 23, 2 }, [52] = { 23, 1 } }, -- Theramore, Dustwallow Marsh > Astranaar, Ashenvale; Everlook, Winterspring
	},
	[66] = { -- Chillwind Camp, Western Plaguelands
		[14] = { [67] = { 21, 4 } }, -- Southshore, Hillsbrad > Light's Hope Chapel, Eastern Plaguelands
	},
	[71] = { -- Morgan's Vigil, Burning Steppes
		[5] = { [74] = { 11, 5 } }, -- Lakeshire, Redridge > Thorium Point, Searing Gorge
		[74] = { [5] = { 10, 8 }, [45] = { 10, 7 } }, -- Thorium Point, Searing Gorge > Lakeshire, Redridge; Nethergarde Keep, Blasted Lands
	},
	[74] = { -- Thorium Point, Searing Gorge
		[6] = { [71] = { 18, 4 } }, -- Ironforge, Dun Morogh > Morgan's Vigil, Burning Steppes
		[71] = { [6] = { 11, 5 } }, -- Morgan's Vigil, Burning Steppes > Ironforge, Dun Morogh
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
	{ spellId = 1225490, multiplier = 1.2 }, -- Frequent Flier
}

-- Taxi nodes whose mount flies at another speed than the taxi map: the whole flight from it is flown at that speed.
-- `PATH_SPEEDS`, `AREA_RAMPS` and `AREA_SPACING` still apply.
sim.NODE_SPEEDS = {
	[559] = 50, -- Summit of Eternity, Mount Hyjal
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
	[182] = { [1] = 30 }, -- Theramore, Dustwallow Marsh > Auberdine, Darkshore
	[225] = { [1] = 30 }, -- Feathermoon, Feralas > Auberdine, Darkshore
	[226] = { [1] = 30 }, -- Auberdine, Darkshore > Feathermoon, Feralas
	[437] = { [1] = 30 }, -- Light's Hope Chapel, Eastern Plaguelands > Ironforge, Dun Morogh
	[11528] = { [1] = 50 }, -- Tainted Foothills, Mount Hyjal > Summit of Eternity, Mount Hyjal
	[11530] = { [1] = 50 }, -- Everlook, Winterspring > Tainted Foothills, Mount Hyjal
}

-- `[pathId] = { takeoff = { speeds }, landing = { speeds } }`: the `AREA_RAMPS` of one path, only where a flight begins or ends on it.
---@type table<number, TaxiTimerLib-1.0_PathRamp>
sim.PATH_RAMPS = {
}

---@diagnostic expect-next-line: deprecated
lib.SetSimulation(sim, MINOR)
