local MAJOR, MINOR = "TaxiTimerLib-1.0", 2
local lib = LibStub(MAJOR, true)
if not lib then return end

local sim = {} ---@class TaxiTimerLib-1.0_Sim

-- What the flights of this game were measured to do, on top of what the taxi data says. Each game has a file like this of its own, as the flights of one do not have to fly like those of another.
-- The speeds are the round numbers the game appears to use, what is flown is slightly faster (40 is flown at 40.33).
-- Record flights and run `scripts/analyze.lua` to see what to add, change or remove here. It reads these tables, so they need to keep their names and layout.

-- The game the `sim_` file that was loaded is for.
sim.FLAVOR = lib.FLAVOR.mainline

-- If the stretch where the path arriving at a taxi node and the path leaving it run alongside each other is skipped when flying past the node (like Ironforge between Kharanos and Menethil Harbor).
sim.SKIP_RETRACED = true

-- The speed of each taxi map. The taxi maps not listed fly at 30.
sim.AREA_SPEEDS = {
	[993] = 50, -- Broken Isles
	[1011] = 40, -- Zandalar
	[1014] = 40, -- Kul Tiras
	[1504] = 50, -- Nazjatar
	[1647] = 40, -- Shadowlands
	[1922] = 50, -- Draenor
	[2046] = 50, -- Zereth Mortis
	[2055] = 50, -- Sepulcher of the First Ones (a raid, there are no positions)
	[2057] = 50, -- Dragon Isles
	[2149] = 25, -- The Nokhud Offensive
	[2175] = 40, -- Zaralek Cavern
	[2241] = 50, -- Emerald Dream
	[2276] = 50, -- Khaz Algar
	[2374] = 50, -- Undermine
	[2401] = 50, -- Founder's Point
	[2402] = 50, -- Razorwind Shores
	[2479] = 50, -- Voidstorm
	[2480] = 50, -- Harandar
}

-- How much longer (or shorter) than the points say the flights of a taxi map are, for the maps where the game gives no positions (instances) to tell that from.
-- The yards of the flight are multiplied by it, so the flights take as long as the recorded ones. The taxi maps not listed are flown as far as the points say.
sim.AREA_DISTANCE_SCALE = {
	[2149] = 1.041, -- The Nokhud Offensive
}

-- Taxi nodes where the game flies into the node and back out when passing through it, whole paths, however much the paths in and out run alongside each other (see `SKIP_RETRACED`).
sim.RETRACE_EXCEPTIONS = {
	[303] = true, -- Valiance Landing Camp, Wintergrasp
	[984] = true, -- Pang's Stead, Valley of the Four Winds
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
	[67] = { -- Light's Hope Chapel, Eastern Plaguelands
		[213] = { [6] = { 52, 4 } }, -- Shattered Sun Staging Area > Ironforge, Dun Morogh
	},
	[72] = { -- Cenarion Hold, Silithus
		[386] = { [653] = { 22, 2 } }, -- Mossy Pile, Un'Goro Crater > Oasis of Vir'sar, Uldum
	},
	[73] = { -- Cenarion Hold, Silithus
		[41] = { [653] = { 20, 2 } }, -- Feathermoon, Feralas > Oasis of Vir'sar, Uldum
		[386] = { [41] = { 21, 2 } }, -- Mossy Pile, Un'Goro Crater > Feathermoon, Feralas
		[653] = { [41] = { 19, 2 }, [386] = { 19, 2 } }, -- Oasis of Vir'sar, Uldum > Feathermoon, Feralas; Mossy Pile, Un'Goro Crater
	},
	[94] = { -- The Exodar
		[624] = { [26] = { 9, 9 } }, -- Azure Watch, Azuremyst Isle > Lor'danel, Darkshore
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
		[79] = { [72] = { 15, 1 }, [73] = { 15, 1 }, [2058] = { 15, 1 }, [2059] = { 15, 1 } }, -- Marshal's Stand, Un'Goro Crater > Cenarion Hold, Silithus; Cenarion Hold, Silithus; Staghelm Point, Silithus; Southwind Village, Silithus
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
	[1381] = { -- Embaari Village, Shadowmoon Valley
		[1476] = { [1383] = { 8, 5 } }, -- Lunarfall (Alliance), Shadowmoon Valley > Path of the Light, Shadowmoon Valley
	},
	[1382] = { -- Twilight Glade, Shadowmoon Valley
		[1509] = { [1467] = { 8, 1 } }, -- Talon Watch, Spires of Arak > The Draakorium, Shadowmoon Valley
	},
	[1383] = { -- Path of the Light, Shadowmoon Valley
		[1381] = { [1556] = { 9, 3 } }, -- Embaari Village, Shadowmoon Valley > Tranquil Court, Shadowmoon Valley
	},
	[1384] = { -- Exile's Rise, Shadowmoon Valley
		[1468] = { [1462] = { 7, 7 } }, -- Elodor (Alliance), Shadowmoon Valley > Terokkar Refuge, Talador
	},
	[1440] = { -- Zangarra, Talador
		[1447] = { [1646] = { 8, 3 } }, -- Fort Wrynn (Alliance), Talador > Vault of the Earth, Tanaan Jungle
	},
	[1447] = { -- Fort Wrynn (Alliance), Talador
		[1448] = { [1645] = { 4, 5 } }, -- Redemption Rise, Talador > The Iron Front, Tanaan Jungle
		[1450] = { [1440] = { 7, 5 } }, -- Shattrath City, Talador > Zangarra, Talador
	},
	[1448] = { -- Redemption Rise, Talador
		[1447] = { [1450] = { 2, 2 } }, -- Fort Wrynn (Alliance), Talador > Shattrath City, Talador
	},
	[1450] = { -- Shattrath City, Talador
		[1453] = { [1502] = { 6, 3 } }, -- Exarch's Refuge, Talador > The Ring of Trials, Nagrand
		[1502] = { [1420] = { 7, 2 }, [1447] = { 7, 3 } }, -- The Ring of Trials, Nagrand > Stormshield (Alliance), Ashran; Fort Wrynn (Alliance), Talador
		[1506] = { [1448] = { 16, 3 } }, -- Telaari Station, Nagrand > Redemption Rise, Talador
	},
	[1453] = { -- Exarch's Refuge, Talador
		[1513] = { [1462] = { 8, 4 } }, -- Apexis Excavation, Spires of Arak > Terokkar Refuge, Talador
	},
	[1467] = { -- The Draakorium, Shadowmoon Valley
		[1382] = { [1556] = { 6, 3 } }, -- Twilight Glade, Shadowmoon Valley > Tranquil Court, Shadowmoon Valley
	},
	[1468] = { -- Elodor (Alliance), Shadowmoon Valley
		[1383] = { [1646] = { 5, 2 } }, -- Path of the Light, Shadowmoon Valley > Vault of the Earth, Tanaan Jungle
		[1556] = { [1646] = { 9, 1 } }, -- Tranquil Court, Shadowmoon Valley > Vault of the Earth, Tanaan Jungle
		[1646] = { [1556] = { 14, 5 } }, -- Vault of the Earth, Tanaan Jungle > Tranquil Court, Shadowmoon Valley
	},
	[1493] = { -- Southport, Spires of Arak
		[1573] = { [1510] = { 19, 6 } }, -- Nivek's Overlook, Nagrand > Pinchwhistle Gearworks, Spires of Arak
	},
	[1502] = { -- The Ring of Trials, Nagrand
		[1450] = { [1503] = { 7, 1 } }, -- Shattrath City, Talador > Throne of the Elements, Nagrand
		[1507] = { [1450] = { 7, 3 } }, -- Yrel's Watch, Nagrand > Shattrath City, Talador
	},
	[1503] = { -- Throne of the Elements, Nagrand
		[1389] = { [1506] = { 14, 4 } }, -- Bloodmaul Slag Mines, Frostfire Ridge > Telaari Station, Nagrand
	},
	[1506] = { -- Telaari Station, Nagrand
		[1503] = { [1573] = { 7, 7 } }, -- Throne of the Elements, Nagrand > Nivek's Overlook, Nagrand
		[1573] = { [1450] = { 9, 2 } }, -- Nivek's Overlook, Nagrand > Shattrath City, Talador
	},
	[1507] = { -- Yrel's Watch, Nagrand
		[1502] = { [1572] = { 6, 5 } }, -- The Ring of Trials, Nagrand > Rilzit's Holdfast, Nagrand
	},
	[1509] = { -- Talon Watch, Spires of Arak
		[1510] = { [1382] = { 9, 4 } }, -- Pinchwhistle Gearworks, Spires of Arak > Twilight Glade, Shadowmoon Valley
	},
	[1511] = { -- Bastion Rise, Gorgrond
		[1645] = { [1518] = { 9, 2 } }, -- The Iron Front, Tanaan Jungle > Wildwood Wash, Gorgrond
	},
	[1754] = { -- The Witchwood, Highmountain
		[1760] = { [1756] = { 6, 2 } }, -- Trueshot Lodge, Highmountain > Shipwreck Cove, Highmountain
	},
	[1755] = { -- Felbane Camp, Highmountain
		[1756] = { [1777] = { 9, 2 } }, -- Shipwreck Cove, Highmountain > Sylvan Falls, Highmountain
	},
	[1856] = { -- Vengeance Point, Broken Shore
		[1942] = { [1858] = { 9, 4 } }, -- Aalgen Point, Broken Shore > Meredil, Suramar
	},
	[1858] = { -- Meredil, Suramar
		[1615] = { [1879] = { 13, 7 } }, -- Challiane's Terrace, Azsuna > Crimson Thicket, Suramar
		[1774] = { [1880] = { 9, 2 } }, -- Dalaran > Irongrove Retreat, Suramar
		[1856] = { [1880] = { 9, 2 } }, -- Vengeance Point, Broken Shore > Irongrove Retreat, Suramar
		[1879] = { [1615] = { 7, 3 }, [1880] = { 7, 5 } }, -- Crimson Thicket, Suramar > Challiane's Terrace, Azsuna; Irongrove Retreat, Suramar
	},
	[1859] = { -- Felblaze Ingress, Azsuna
		[1615] = { [1774] = { 12, 4 } }, -- Challiane's Terrace, Azsuna > Dalaran
		[1774] = { [1615] = { 11, 5 } }, -- Dalaran > Challiane's Terrace, Azsuna
	},
	[1879] = { -- Crimson Thicket, Suramar
		[1858] = { [1863] = { 6, 4 } }, -- Meredil, Suramar > Hafr Fjall, Stormheim
		[1863] = { [1858] = { 6, 5 } }, -- Hafr Fjall, Stormheim > Meredil, Suramar
	},
	[1880] = { -- Irongrove Retreat, Suramar
		[1777] = { [1858] = { 8, 5 } }, -- Sylvan Falls, Highmountain > Meredil, Suramar
		[1858] = { [1777] = { 2, 4 } }, -- Meredil, Suramar > Sylvan Falls, Highmountain
	},
	[1965] = { -- Nesingwary's Gameland, Zuldazar
		[2078] = { [2126] = { 10, 4 } }, -- Fort Victory, Nazmir > Scaletrader Post, Zuldazar
		[2126] = { [2078] = { 6, 3 } }, -- Scaletrader Post, Zuldazar > Fort Victory, Nazmir
	},
	[2033] = { -- Fallhaven, Drustvar
		[2037] = { [2106] = { 7, 4 } }, -- Barbthorn Ridge, Drustvar > Arom's Stand, Drustvar
	},
	[2034] = { -- Hangman's Point, Drustvar
		[2035] = { [2033] = { 5, 4 } }, -- Fletcher's Hollow, Drustvar > Fallhaven, Drustvar
	},
	[2035] = { -- Fletcher's Hollow, Drustvar
		[2042] = { [2106] = { 7, 4 } }, -- Vigil Hill, Tiragarde Sound > Arom's Stand, Drustvar
	},
	[2042] = { -- Vigil Hill, Tiragarde Sound
		[2079] = { [2035] = { 13, 3 } }, -- Kennings Lodge, Tiragarde Sound > Fletcher's Hollow, Drustvar
	},
	[2058] = { -- Staghelm Point, Silithus
		[41] = { [386] = { 19, 4 } }, -- Feathermoon, Feralas > Mossy Pile, Un'Goro Crater
		[386] = { [653] = { 14, 5 } }, -- Mossy Pile, Un'Goro Crater > Oasis of Vir'sar, Uldum
		[653] = { [41] = { 17, 4 }, [386] = { 17, 4 } }, -- Oasis of Vir'sar, Uldum > Feathermoon, Feralas; Mossy Pile, Un'Goro Crater
	},
	[2059] = { -- Southwind Village, Silithus
		[386] = { [653] = { 17, 4 } }, -- Mossy Pile, Un'Goro Crater > Oasis of Vir'sar, Uldum
		[569] = { [653] = { 21, 3 } }, -- Stonemaul Hold, Feralas > Oasis of Vir'sar, Uldum
		[653] = { [386] = { 15, 2 }, [569] = { 15, 2 } }, -- Oasis of Vir'sar, Uldum > Mossy Pile, Un'Goro Crater; Stonemaul Hold, Feralas
	},
	[2060] = { -- Hatherford, Tiragarde Sound
		[2083] = { [2084] = { 5, 3 }, [2086] = { 5, 3 } }, -- Tradewinds Market, Tiragarde Sound > Norwington Estate, Tiragarde Sound; Brennadam, Stormsong Valley
	},
	[2074] = { -- Bridgeport, Tiragarde Sound
		[2079] = { [2083] = { 12, 1 }, [2096] = { 12, 1 } }, -- Kennings Lodge, Tiragarde Sound > Tradewinds Market, Tiragarde Sound; Tol Dagor, Tiragarde Sound
		[2084] = { [2079] = { 15, 1 } }, -- Norwington Estate, Tiragarde Sound > Kennings Lodge, Tiragarde Sound
	},
	[2076] = { -- Atal'Gral, Zuldazar
		[2147] = { [2126] = { 4, 4 } }, -- Castaway Encampment, Zuldazar > Scaletrader Post, Zuldazar
	},
	[2079] = { -- Kennings Lodge, Tiragarde Sound
		[2023] = { [2074] = { 7, 3 } }, -- Freehold, Tiragarde Sound > Bridgeport, Tiragarde Sound
		[2074] = { [2023] = { 8, 1 } }, -- Bridgeport, Tiragarde Sound > Freehold, Tiragarde Sound
	},
	[2080] = { -- Grimwatt's Crash, Nazmir
		[2145] = { [2112] = { 7, 6 } }, -- Verdant Hollow, Zuldazar > Vulture's Nest, Vol'dun
	},
	[2084] = { -- Norwington Estate, Tiragarde Sound
		[2060] = { [2102] = { 11, 4 } }, -- Hatherford, Tiragarde Sound > Roughneck Camp, Tiragarde Sound
		[2102] = { [2074] = { 7, 3 } }, -- Roughneck Camp, Tiragarde Sound > Bridgeport, Tiragarde Sound
	},
	[2086] = { -- Brennadam, Stormsong Valley
		[2060] = { [2085] = { 14, 5 } }, -- Hatherford, Tiragarde Sound > Tidecross, Stormsong Valley
		[2085] = { [2101] = { 11, 4 } }, -- Tidecross, Stormsong Valley > The Amber Waves, Stormsong Valley
	},
	[2089] = { -- Seekers Vista, Stormsong Valley
		[2085] = { [2442] = { 15, 3 } }, -- Tidecross, Stormsong Valley > Overspark Expedition Camp, Mechagon
	},
	[2097] = { -- Deadwash, Stormsong Valley
		[2101] = { [2138] = { 7, 4 } }, -- The Amber Waves, Stormsong Valley > Fort Daelin, Stormsong Valley
	},
	[2101] = { -- The Amber Waves, Stormsong Valley
		[2086] = { [2097] = { 5, 4 } }, -- Brennadam, Stormsong Valley > Deadwash, Stormsong Valley
	},
	[2102] = { -- Roughneck Camp, Tiragarde Sound
		[2084] = { [2087] = { 8, 3 } }, -- Norwington Estate, Tiragarde Sound > Outrigger Post, Tiragarde Sound
		[2087] = { [2084] = { 5, 4 }, [2137] = { 5, 4 } }, -- Outrigger Post, Tiragarde Sound > Norwington Estate, Tiragarde Sound; Millstone Hamlet, Stormsong Valley
		[2137] = { [2084] = { 18, 4 } }, -- Millstone Hamlet, Stormsong Valley > Norwington Estate, Tiragarde Sound
	},
	[2106] = { -- Arom's Stand, Drustvar
		[2107] = { [2035] = { 6, 4 } }, -- Watchman's Rise, Drustvar > Fletcher's Hollow, Drustvar
	},
	[2109] = { -- Whitegrove Chapel, Drustvar
		[2087] = { [2442] = { 6, 2 } }, -- Outrigger Post, Tiragarde Sound > Overspark Expedition Camp, Mechagon
	},
	[2110] = { -- Shatterstone Harbor, Vol'dun
		[2112] = { [2119] = { 9, 5 } }, -- Vulture's Nest, Vol'dun > Sanctuary of the Devoted, Vol'dun
		[2119] = { [2112] = { 11, 5 } }, -- Sanctuary of the Devoted, Vol'dun > Vulture's Nest, Vol'dun
	},
	[2112] = { -- Vulture's Nest, Vol'dun
		[2080] = { [2120] = { 11, 5 } }, -- Grimwatt's Crash, Nazmir > Tortaka Refuge, Vol'dun
		[2120] = { [2110] = { 8, 5 } }, -- Tortaka Refuge, Vol'dun > Shatterstone Harbor, Vol'dun
	},
	[2114] = { -- Deadwood Cove, Vol'dun
		[2119] = { [2148] = { 10, 5 } }, -- Sanctuary of the Devoted, Vol'dun > Mugamba Overlook, Zuldazar
	},
	[2126] = { -- Scaletrader Post, Zuldazar
		[1965] = { [2076] = { 6, 3 } }, -- Nesingwary's Gameland, Zuldazar > Atal'Gral, Zuldazar
	},
	[2137] = { -- Millstone Hamlet, Stormsong Valley
		[2102] = { [2138] = { 18, 6 } }, -- Roughneck Camp, Tiragarde Sound > Fort Daelin, Stormsong Valley
		[2138] = { [2102] = { 4, 5 } }, -- Fort Daelin, Stormsong Valley > Roughneck Camp, Tiragarde Sound
		[2442] = { [2102] = { 18, 5 } }, -- Overspark Expedition Camp, Mechagon > Roughneck Camp, Tiragarde Sound
	},
	[2138] = { -- Fort Daelin, Stormsong Valley
		[2089] = { [2137] = { 6, 1 } }, -- Seekers Vista, Stormsong Valley > Millstone Hamlet, Stormsong Valley
		[2097] = { [2089] = { 8, 6 } }, -- Deadwash, Stormsong Valley > Seekers Vista, Stormsong Valley
		[2137] = { [2089] = { 9, 6 } }, -- Millstone Hamlet, Stormsong Valley > Seekers Vista, Stormsong Valley
	},
	[2277] = { -- Proudmoore Keep, Tiragarde Sound
		[2278] = { [2060] = { 6, 4 } }, -- Mariner's Row, Tiragarde Sound > Hatherford, Tiragarde Sound
	},
	[2395] = { -- Oribos
		[2514] = { [2564] = { 15, 2 } }, -- Pridefall Hamlet, Revendreth > Theater of Pain, Maldraxxus
		[2564] = { [2514] = { 22, 2 } }, -- Theater of Pain, Maldraxxus > Pridefall Hamlet, Revendreth
	},
	[2407] = { -- Utama's Stand, Nazjatar
		[2410] = { [2406] = { 9, 2 } }, -- Ashen Strand, Nazjatar > Orise's Vigil, Nazjatar
	},
	[2564] = { -- Theater of Pain, Maldraxxus
		[2395] = { [2561] = { 20, 3 } }, -- Oribos > Renounced Bastille, Maldraxxus
		[2561] = { [2558] = { 7, 4 } }, -- Renounced Bastille, Maldraxxus > The Spearhead, Maldraxxus
	},
	[2792] = { -- Maruukai, Ohn'ahran Plains
		[2795] = { [2799] = { 10, 3 } }, -- Broadhoof Outpost, Ohn'ahran Plains > Rusza'thar Reach, Ohn'ahran Plains
		[2797] = { [2794] = { 7, 3 } }, -- Emberwatch, Ohn'ahran Plains > Teerakai, Ohn'ahran Plains
	},
	[2806] = { -- Life Vault Ruins, The Waking Shores
		[2805] = { [2807] = { 6, 3 } }, -- Wingrest Embassy, The Waking Shores > Ruby Life Pools, The Waking Shores
		[2807] = { [2805] = { 4, 2 }, [2817] = { 5, 4 } }, -- Ruby Life Pools, The Waking Shores > Wingrest Embassy, The Waking Shores; Skytop Observatory, The Waking Shores
	},
	[2810] = { -- Valdrakken, Thaldraszus
		[2799] = { [2811] = { 7, 4 } }, -- Rusza'thar Reach, Ohn'ahran Plains > Gelikyr Post, Thaldraszus
		[2813] = { [2866] = { 9, 3 } }, -- Algeth'era, Thaldraszus > Cascades Canyon, Ohn'ahran Plains
	},
	[2811] = { -- Gelikyr Post, Thaldraszus
		[2810] = { [2818] = { 6, 3 } }, -- Valdrakken, Thaldraszus > Vault of the Incarnates, Thaldraszus
	},
	[2813] = { -- Algeth'era, Thaldraszus
		[2817] = { [2810] = { 6, 4 } }, -- Skytop Observatory, The Waking Shores > Valdrakken, Thaldraszus
	},
	[2817] = { -- Skytop Observatory, The Waking Shores
		[2805] = { [2813] = { 5, 4 } }, -- Wingrest Embassy, The Waking Shores > Algeth'era, Thaldraszus
	},
	[2866] = { -- Cascades Canyon, Ohn'ahran Plains
		[2867] = { [2810] = { 18, 2 } }, -- The Throughway, Zaralek Cavern > Valdrakken, Thaldraszus
	},
	[2867] = { -- The Throughway, Zaralek Cavern
		[2866] = { [2863] = { 17, 2 } }, -- Cascades Canyon, Ohn'ahran Plains > Loamm, Zaralek Cavern
	},
	[2874] = { -- Old Loamm Road, Ohn'ahran Plains
		[2794] = { [2875] = { 5, 1 } }, -- Teerakai, Ohn'ahran Plains > Old Loamm Road, Zaralek Cavern
	},
	[2875] = { -- Old Loamm Road, Zaralek Cavern
		[2865] = { [2874] = { 6, 1 } }, -- Dragonscale Camp, Zaralek Cavern > Old Loamm Road, Ohn'ahran Plains
	},
	[2904] = { -- Eye of Ysera, The Emerald Dream
		[2903] = { [2905] = { 11, 7 } }, -- Verdant Landing, The Emerald Dream > Wellspring Overlook, The Emerald Dream
	},
	[2920] = { -- Faerin's Advance, Azj-Kahet
		[2882] = { [2950] = { 9, 4 } }, -- Weaver's Lair, Azj-Kahet > The Aegis Wall, Hallowfall
		[2950] = { [2882] = { 9, 4 } }, -- The Aegis Wall, Hallowfall > Weaver's Lair, Azj-Kahet
	},
	[2922] = { -- Dunelle's Kindness, Hallowfall
		[2941] = { [2962] = { 10, 6 } }, -- Mereldar, Hallowfall > Gundargaz, The Ringing Deeps
	},
	[2923] = { -- Lightspark, Hallowfall
		[2950] = { [2941] = { 9, 1 } }, -- The Aegis Wall, Hallowfall > Mereldar, Hallowfall
	},
	[2926] = { -- Camp Murroch, The Ringing Deeps
		[2925] = { [2920] = { 6, 3 } }, -- Opportunity Point, The Ringing Deeps > Faerin's Advance, Azj-Kahet
	},
	[2943] = { -- Lorel's Crossing, Hallowfall
		[2941] = { [2944] = { 5, 2 } }, -- Mereldar, Hallowfall > Hillhelm Family Farm, Hallowfall
		[2942] = { [2922] = { 7, 2 } }, -- Priory of the Sacred Flame, Hallowfall > Dunelle's Kindness, Hallowfall
		[2944] = { [2941] = { 10, 2 } }, -- Hillhelm Family Farm, Hallowfall > Mereldar, Hallowfall
	},
	[2962] = { -- Gundargaz, The Ringing Deeps
		[2928] = { [2950] = { 21, 4 } }, -- Dornogal, Isle of Dorn > The Aegis Wall, Hallowfall
		[2950] = { [2928] = { 14, 3 } }, -- The Aegis Wall, Hallowfall > Dornogal, Isle of Dorn
	},
	[2979] = { -- The Common, Razorwind Shores
		[2980] = { [2972] = { 4, 5 } }, -- The Bloom, Razorwind Shores > Entrance Gate, Razorwind Shores
	},
	[2980] = { -- The Bloom, Razorwind Shores
		[2973] = { [2978] = { 5, 3 } }, -- Saltfang Shoals East, Razorwind Shores > Cragthorn Highlands, Razorwind Shores
		[2976] = { [2979] = { 4, 3 } }, -- The Bluffs, Razorwind Shores > The Common, Razorwind Shores
		[2979] = { [2976] = { 4, 3 } }, -- The Common, Razorwind Shores > The Bluffs, Razorwind Shores
	},
	[3075] = { -- The Outer Banks, Founder's Point
		[3076] = { [3074] = { 5, 3 } }, -- Small Aerie, Founder's Point > Mear's Farm, Founder's Point
	},
	[3076] = { -- Small Aerie, Founder's Point
		[3074] = { [3078] = { 6, 5 } }, -- Mear's Farm, Founder's Point > Brumewood Hollow, Founder's Point
		[3075] = { [3073] = { 6, 4 } }, -- The Outer Banks, Founder's Point > Town Center, Founder's Point
		[3077] = { [3073] = { 8, 5 } }, -- Gilded Oaks, Founder's Point > Town Center, Founder's Point
	},
	[3131] = { -- Sanctum of Light, Silvermoon City
		[3133] = { [3125] = { 12, 4 } }, -- Fairbreeze Village, Eversong Woods > Terrace of the Sun, Isle of Quel'Danas
	},
	[3133] = { -- Fairbreeze Village, Eversong Woods
		[3134] = { [3131] = { 7, 6 } }, -- Tranquillien, Eversong Woods > Sanctum of Light, Silvermoon City
	},
	[3134] = { -- Tranquillien, Eversong Woods
		[67] = { [3133] = { 33, 4 } }, -- Light's Hope Chapel, Eastern Plaguelands > Fairbreeze Village, Eversong Woods
	},
	[3168] = { -- Tokka's Landing, The Coiled Isle
		[3131] = { [3288] = { 24, 5 } }, -- Sanctum of Light, Silvermoon City > Amani Foothold, Vaults of Atal'Utek
	},
	[3305] = { -- Labyrinth, Entrance to Halazzi's Lair
		[3306] = { [3307] = { 4, 1 } }, -- Labyrinth, Halazzi's Lair > Labyrinth, Entrance to The Central Chamber
	},
	[3307] = { -- Labyrinth, Entrance to The Central Chamber
		[3305] = { [3308] = { 6, 1 } }, -- Labyrinth, Entrance to Halazzi's Lair > Labyrinth, Central Chamber
	},
	[3309] = { -- Labyrinth, Entrance to The Catacombs
		[3300] = { [3310] = { 8, 1 } }, -- Labyrinth, Chamber of Rites > Labyrinth, The Catacombs
		[3310] = { [3300] = { 6, 1 } }, -- Labyrinth, The Catacombs > Labyrinth, Chamber of Rites
	},
	[3310] = { -- Labyrinth, The Catacombs
		[3309] = { [3312] = { 6, 1 } }, -- Labyrinth, Entrance to The Catacombs > Labyrinth, Entrance to The Cave Towers
		[3312] = { [3309] = { 9, 1 } }, -- Labyrinth, Entrance to The Cave Towers > Labyrinth, Entrance to The Catacombs
	},
}

-- Where the bar shows a taxi node that is flown past, where it was seen to be another place than the last point that is flown of the path arriving (which `NODE_JOINS` and the rules above give), as it is where the route divides to cut the corner there.
-- `[node] = { [from] = { [to] = point } }` when flying from the taxi node `from` past `node` to the taxi node `to`: `point` is the last point of the path arriving at `node` that the taxi node is shown at.
-- `[node] = { [from] = point }` is for every taxi node it goes on to, where the flights to more than one of them show the same place (the route divides in one place on the way, which all of them fly).
-- This only moves where the taxi node is on the timeline, how long the flight takes is the same.
sim.NODE_STOPS = {
	[1745] = { -- Lorna's Watch, Stormheim
		[1863] = { [1759] = 7 }, -- Hafr Fjall, Stormheim > Ironhorn Enclave, Highmountain
	},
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
	[252] = 45, -- Wyrmrest Temple, Dragonblight
	[653] = 20, -- Oasis of Vir'sar, Uldum
	[2137] = 50, -- Millstone Hamlet, Stormsong Valley
}

-- Paths that change how fast the rest of the flight is flown: a flight that flies on from one flies everything after it at this share of the speeds it would have.
-- A flight that ends on the path is not changed.
---@type table<number, number>
sim.PATH_SHARES = {
	[9758] = 1.3, -- Camp Murroch, The Ringing Deeps > Opportunity Point, The Ringing Deeps
	[9761] = 0.8, -- Dornogal, Isle of Dorn > Gundargaz, The Ringing Deeps
}

-- Taxi maps where the stopwatch keeps the estimate and is not adjusted while we fly.
sim.AREA_FIXED_TIME = {
	[2276] = true, -- Khaz Algar
}

-- Taxi maps where flights speed up after taking off and slow down before landing.
-- The takeoff speeds are flown from the first points of the flight, one per point. The landing speeds are flown from the last points before the destination, one per point, the last being the point before the destination.
-- Paths in `PATH_SPEEDS` have their own speeds and do not use these.
---@type table<number, TaxiTimerLib-1.0_TaxiAreaRamp>
sim.AREA_RAMPS = {
	[993] = { takeoff = { 15, 30, 40 }, landing = {} }, -- Broken Isles
	[1011] = { takeoff = { 25, 25 }, landing = { 25, 15 } }, -- Zandalar
	[1014] = { takeoff = { 25, 25 }, landing = { 25, 15 } }, -- Kul Tiras
	[1647] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Shadowlands
	[1922] = { takeoff = { 30, 30, 40 }, landing = { 40, 30 } }, -- Draenor
	[2046] = { takeoff = { 25, 30, 40 }, landing = { 40, 30, 25 } }, -- Zereth Mortis
	[2175] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Zaralek Cavern
	[2276] = { takeoff = { 30 }, landing = {} }, -- Khaz Algar
	[2479] = { takeoff = { 20 }, landing = {} },
	[2480] = { takeoff = { 35, 35 }, landing = { 35 } },
}

-- Taxi maps where the flight is slower the closer the points are to each other, as `{ yards, speed }` in rising order: a stretch between two points shorter than the yards is flown at the speed.
-- This is what fits the recorded flights best, the game does not tell us why it flies slower there.
-- Stretches with a speed from `PATH_SPEEDS` or `AREA_RAMPS` do not use these.
sim.AREA_SPACING = {
	[993] = { { 60, 15 }, { 100, 30 }, { 130, 40 } }, -- Broken Isles
	[1922] = { { 100, 40 } }, -- Draenor
	[2175] = { { 80, 15 }, { 100, 35 } }, -- Zaralek Cavern
}

-- Networks that are flown by speeds of their own, by the network (`taxinetworks` in the db file: taxi nodes no path leads from to the rest of their continent).
-- A flight from a taxi node of a network that has a speed here goes by these three tables in place of `AREA_SPEEDS`, `AREA_RAMPS` and `AREA_SPACING`, each is like the one it stands in for.
sim.NETWORK_SPEEDS = {
	[1838] = 50, -- Thorim's Peak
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
	[316] = { [1] = 30 }, -- Nighthaven, Moonglade > Thunder Bluff, Mulgore
	[4222] = { [1] = 40 }, -- Redemption Rise, Talador > Fort Wrynn (Alliance), Talador
	[4225] = { [1] = 40, [6] = 45, [8] = 40 }, -- Fort Wrynn (Alliance), Talador > Zangarra, Talador
	[4232] = { [1] = 40 }, -- Exarch's Refuge, Talador > Shattrath City, Talador
	[4234] = { [1] = 40 }, -- Redemption Rise, Talador > Shattrath City, Talador
	[4235] = { [3] = 40, [4] = 50, [5] = 40 }, -- Shattrath City, Talador > Redemption Rise, Talador
	[4277] = { [1] = 50 }, -- Twilight Glade, Shadowmoon Valley > The Draakorium, Shadowmoon Valley
	[4280] = { [1] = 40, [4] = 50, [5] = 40 }, -- Path of the Light, Shadowmoon Valley > Elodor (Alliance), Shadowmoon Valley
	[4370] = { [1] = 40, [4] = 45 }, -- The Ring of Trials, Nagrand > Yrel's Watch, Nagrand
	[4375] = { [1] = 45, [7] = 40, [8] = 30 }, -- Yrel's Watch, Nagrand > The Ring of Trials, Nagrand
	[4426] = { [8] = 40 }, -- Pinchwhistle Gearworks, Spires of Arak > Talon Watch, Spires of Arak
	[4428] = { [3] = 40, [7] = 50, [10] = 40 }, -- Southport, Spires of Arak > Pinchwhistle Gearworks, Spires of Arak
	[4446] = { [1] = 40, [4] = 50 }, -- The Ring of Trials, Nagrand > Shattrath City, Talador
	[4447] = { [1] = 40, [4] = 50 }, -- Shattrath City, Talador > The Ring of Trials, Nagrand
	[4542] = { [7] = 40 }, -- Apexis Excavation, Spires of Arak > Exarch's Refuge, Talador
	[4756] = { [1] = 40, [4] = 50, [7] = 40 }, -- Shattrath City, Talador > Fort Wrynn (Alliance), Talador
	[4787] = { [19] = 40 }, -- Stormshield (Alliance), Ashran > Shattrath City, Talador
	[4788] = { [3] = 40, [4] = 50 }, -- Shattrath City, Talador > Stormshield (Alliance), Ashran
	[4842] = { [18] = 45, [19] = 40 }, -- Nivek's Overlook, Nagrand > Southport, Spires of Arak
	[4855] = { [1] = 40 }, -- Yrel's Watch, Nagrand > Rilzit's Holdfast, Nagrand
	[5048] = { [9] = 40, [10] = 30 }, -- Lion's Watch, Tanaan Jungle > Aktar's Post, Tanaan Jungle
	[5049] = { [1] = 40, [4] = 50, [7] = 40 }, -- Lion's Watch, Tanaan Jungle > Vault of the Earth, Tanaan Jungle
	[5050] = { [13] = 40 }, -- Lion's Watch, Tanaan Jungle > The Iron Front, Tanaan Jungle
	[5063] = { [1] = 30, [4] = 40, [5] = 50, [10] = 40 }, -- Vault of the Earth, Tanaan Jungle > The Iron Front, Tanaan Jungle
	[5072] = { [1] = 45, [5] = 50 }, -- Zangarra, Talador > Vault of the Earth, Tanaan Jungle
	[5088] = { [1] = 15, [2] = 30, [3] = 40, [4] = 50, [15] = 40, [16] = 30 }, -- Vault of the Earth, Tanaan Jungle > Elodor (Alliance), Shadowmoon Valley
	[5090] = { [1] = 15, [2] = 30, [3] = 40, [4] = 50 }, -- The Iron Front, Tanaan Jungle > Fort Wrynn (Alliance), Talador
	[5111] = { [8] = 35 }, -- Malo's Lookout, Tanaan Jungle > Aktar's Post, Tanaan Jungle
	[5360] = { [1] = 30, [9] = 45, [10] = 50, [11] = 40, [12] = 30 }, -- Lorlathil, Val'sharah > Challiane's Terrace, Azsuna
	[5361] = { [5] = 45, [6] = 40, [7] = 35, [8] = 30 }, -- Challiane's Terrace, Azsuna > Lorlathil, Val'sharah
	[5545] = { [1] = 40, [5] = 50, [7] = 40 }, -- Felbane Camp, Highmountain > Sylvan Falls, Highmountain
	[5551] = { [3] = 40 }, -- Lorna's Watch, Stormheim > Ironhorn Enclave, Highmountain
	[5569] = { [1] = 40 }, -- Sylvan Falls, Highmountain > Trueshot Lodge, Highmountain
	[5573] = { [3] = 40, [4] = 50 }, -- Sylvan Falls, Highmountain > Felbane Camp, Highmountain
	[5821] = { [1] = 15, [2] = 30, [3] = 40, [4] = 50 }, -- Hafr Fjall, Stormheim > Lorna's Watch, Stormheim
	[5842] = { [1] = 40, [4] = 50, [8] = 40 }, -- Hafr Fjall, Stormheim > Dalaran
	[5867] = { [4] = 30, [5] = 35, [7] = 40, [10] = 30 }, -- Irongrove Retreat, Suramar > Sylvan Falls, Highmountain
	[5890] = { [1] = 30, [4] = 35, [6] = 30 }, -- Irongrove Retreat, Suramar > Lorlathil, Val'sharah
	[5891] = { [1] = 30, [10] = 35, [11] = 40, [12] = 45, [13] = 40 }, -- Lorlathil, Val'sharah > Irongrove Retreat, Suramar
	[5908] = { [1] = 40, [6] = 50 }, -- Meredil, Suramar > Challiane's Terrace, Azsuna
	[5982] = { [1] = 50 }, -- Meredil, Suramar > Crimson Thicket, Suramar
	[6124] = { [8] = 40, [9] = 30, [10] = 50, [11] = 20, [12] = 50 }, -- Dalaran > Deliverance Point, Broken Shore
	[6126] = { [1] = 40, [4] = 50 }, -- Deliverance Point, Broken Shore > Aalgen Point, Broken Shore
	[6466] = { [6] = 30 }, -- Barbthorn Ridge, Drustvar > Fallhaven, Drustvar
	[6650] = { [1] = 20, [3] = 30, [4] = 40 }, -- Bridgeport, Tiragarde Sound > Tol Dagor, Tiragarde Sound
	[6687] = { [9] = 35, [10] = 30, [11] = 40 }, -- Fletcher's Hollow, Drustvar > Arom's Stand, Drustvar
	[6688] = { [1] = 15, [2] = 25, [3] = 40, [12] = 25 }, -- Arom's Stand, Drustvar > Fletcher's Hollow, Drustvar
	[6765] = { [1] = 15, [2] = 25, [3] = 40, [11] = 25 }, -- Scaletrader Post, Zuldazar > Atal'Gral, Zuldazar
	[6932] = { [1] = 40 }, -- Millstone Hamlet, Stormsong Valley > Roughneck Camp, Tiragarde Sound
	[6943] = { [1] = 40, [6] = 25 }, -- Atal'Gral, Zuldazar > Castaway Encampment, Zuldazar
	[7182] = { [1] = 20, [3] = 30, [4] = 40 }, -- Bridgeport, Tiragarde Sound > Tradewinds Market, Tiragarde Sound
	[7290] = { [9] = 50 }, -- Tortaka Refuge, Vol'dun > Redfield's Watch, Nazmir
	[7646] = { [1] = 50 }, -- Overspark Expedition Camp, Mechagon > Millstone Hamlet, Stormsong Valley
	[7744] = { [3] = 50, [8] = 25 }, -- Overspark Expedition Camp, Mechagon > Whitegrove Chapel, Drustvar
	[7746] = { [1] = 50 }, -- Seekers Vista, Stormsong Valley > Overspark Expedition Camp, Mechagon
	[7916] = { [1] = 15, [2] = 25, [4] = 40, [5] = 65, [6] = 100, [7] = 300, [13] = 100, [16] = 65, [17] = 40 }, -- Oribos > Pridefall Hamlet, Revendreth
	[7917] = { [4] = 65, [5] = 100, [6] = 300, [11] = 100, [12] = 65, [13] = 40, [14] = 25 }, -- Pridefall Hamlet, Revendreth > Oribos
	[8012] = { [1] = 50, [7] = 300, [13] = 100, [16] = 65, [17] = 40 }, -- Aspirant's Rest, Bastion > Oribos
	[8013] = { [5] = 65, [6] = 100, [8] = 300, [14] = 100, [17] = 65, [18] = 40 }, -- Oribos > Aspirant's Rest, Bastion
	[8318] = { [1] = 15, [2] = 25, [4] = 40, [5] = 65, [6] = 100, [7] = 300, [14] = 100, [15] = 65, [16] = 55, [17] = 50, [20] = 45, [21] = 40 }, -- Oribos > Theater of Pain, Maldraxxus
	[8319] = { [4] = 50, [8] = 65, [10] = 300, [17] = 100, [18] = 65, [20] = 40, [21] = 25 }, -- Theater of Pain, Maldraxxus > Oribos
	[8431] = { [5] = 65, [7] = 100, [8] = 300, [10] = 250, [11] = 200, [12] = 100, [14] = 40 }, -- Oribos > Tirna Vaal, Ardenweald
	[8432] = { [11] = 65, [13] = 100, [14] = 300, [16] = 250, [17] = 200, [18] = 100, [20] = 65, [22] = 40 }, -- Tirna Vaal, Ardenweald > Oribos
	[8557] = { [1] = 45, [4] = 70, [5] = 100, [8] = 300, [15] = 155, [16] = 60, [17] = 40 }, -- Oribos > Tazavesh, the Veiled Market
	[8558] = { [1] = 50, [4] = 300, [11] = 100, [13] = 65, [14] = 50, [15] = 45 }, -- Tazavesh, the Veiled Market > Oribos
	[8673] = { [1] = 40, [3] = 50, [4] = 40 }, -- Antecedent Isle, Zereth Mortis > Zovaal's Grasp, Zereth Mortis
	[8674] = { [1] = 40, [3] = 50, [4] = 40 }, -- Zovaal's Grasp, Zereth Mortis > Antecedent Isle, Zereth Mortis
	[8684] = { [1] = 50, [3] = 40 }, -- Sepulcher Of The First Ones, Zereth Mortis > Sepulcher Overlook, Zereth Mortis
	[9353] = { [1] = 25, [3] = 40 }, -- Dragonscale Camp, Zaralek Cavern > Loamm, Zaralek Cavern
	[9354] = { [1] = 25, [3] = 40 }, -- Valdrakken, Thaldraszus > Cascades Canyon, Ohn'ahran Plains
	[9355] = { [1] = 40, [3] = 30, [18] = 40 }, -- Cascades Canyon, Ohn'ahran Plains > The Throughway, Zaralek Cavern
	[9356] = { [2] = 40 }, -- The Throughway, Zaralek Cavern > Loamm, Zaralek Cavern
	[9358] = { [3] = 30, [14] = 30, [16] = 40 }, -- The Throughway, Zaralek Cavern > Cascades Canyon, Ohn'ahran Plains
	[9374] = { [7] = 25 }, -- Dragonscale Camp, Zaralek Cavern > Old Loamm Road, Zaralek Cavern
	[9375] = { [8] = 25 }, -- Dragonscale Camp, Zaralek Cavern > Lookout Breach, Zaralek Cavern
	[9376] = { [3] = 40 }, -- Old Loamm Road, Zaralek Cavern > Dragonscale Camp, Zaralek Cavern
	[9377] = { [3] = 25, [21] = 40 }, -- Old Loamm Road, Zaralek Cavern > Old Loamm Road, Ohn'ahran Plains
	[9378] = { [3] = 50 }, -- Old Loamm Road, Ohn'ahran Plains > Shady Sanctuary, Ohn'ahran Plains
	[9379] = { [3] = 50 }, -- Old Loamm Road, Ohn'ahran Plains > Teerakai, Ohn'ahran Plains
	[9380] = { [1] = 50 }, -- Teerakai, Ohn'ahran Plains > Old Loamm Road, Ohn'ahran Plains
	[9382] = { [1] = 25 }, -- Old Loamm Road, Ohn'ahran Plains > Old Loamm Road, Zaralek Cavern
	[9386] = { [3] = 25 }, -- Lookout Breach, Zaralek Cavern > Lookout Breach, Azure Span
	[9751] = { [16] = 45, [17] = 40, [18] = 50 }, -- Gundargaz, The Ringing Deeps > Dornogal, Isle of Dorn
	[9760] = { [10] = 62.5 }, -- Gundargaz, The Ringing Deeps > Dunelle's Kindness, Hallowfall
	[9761] = { [1] = 43.75, [4] = 37.5, [5] = 31.25, [6] = 62.5, [7] = 100, [9] = 62.5, [10] = 43.75, [15] = 55, [16] = 35, [21] = 30 }, -- Dornogal, Isle of Dorn > Gundargaz, The Ringing Deeps
	[9764] = { [10] = 62.5, [13] = 50 }, -- Gundargaz, The Ringing Deeps > The Aegis Wall, Hallowfall
	[10148] = { [1] = 50 }, -- Opportunity Point, The Ringing Deeps > Gutterville, The Ringing Deeps
	[11186] = { [1] = 30, [3] = 45, [4] = 50, [8] = 45, [9] = 30 }, -- The Den, Harandar > Har'athir, Harandar
}

-- The speeds a path is flown at when the flight takes off on it or lands on it, as `[pathId] = { takeoff = { speed of each point }, landing = { speed of each point } }`. They are the speeds of `AREA_RAMPS` for the path: the ramps of the taxi map are not used at the end of the flight where the path has its own.
-- A flight that passes through a taxi node does not take off or land there, it keeps its speed, so these are only used where the flight begins or ends. `PATH_SPEEDS` are used wherever the path is flown.
-- These speeds are not part of the client data, so they come from recorded flights.
---@type table<number, TaxiTimerLib-1.0_PathRamp>
sim.PATH_RAMPS = {
	[4222] = { takeoff = { 30, 30 }, landing = { 35, 25 } }, -- Redemption Rise, Talador > Fort Wrynn (Alliance), Talador
	[4225] = { takeoff = { 30, 30 } }, -- Fort Wrynn (Alliance), Talador > Zangarra, Talador
	[4232] = { takeoff = { 30, 30 } }, -- Exarch's Refuge, Talador > Shattrath City, Talador
	[4234] = { takeoff = { 30, 30 }, landing = { 30 } }, -- Redemption Rise, Talador > Shattrath City, Talador
	[4235] = { landing = { 30 } }, -- Shattrath City, Talador > Redemption Rise, Talador
	[4280] = { takeoff = { 30, 30 } }, -- Path of the Light, Shadowmoon Valley > Elodor (Alliance), Shadowmoon Valley
	[4370] = { takeoff = { 30, 30 }, landing = { 40, 30 } }, -- The Ring of Trials, Nagrand > Yrel's Watch, Nagrand
	[4375] = { takeoff = { 30, 30, 40 } }, -- Yrel's Watch, Nagrand > The Ring of Trials, Nagrand
	[4426] = { takeoff = { 30, 30, 40 } }, -- Pinchwhistle Gearworks, Spires of Arak > Talon Watch, Spires of Arak
	[4428] = { landing = { 30 } }, -- Southport, Spires of Arak > Pinchwhistle Gearworks, Spires of Arak
	[4446] = { takeoff = { 30, 30 }, landing = { 40, 30 } }, -- The Ring of Trials, Nagrand > Shattrath City, Talador
	[4447] = { takeoff = { 30, 30 }, landing = { 40, 30 } }, -- Shattrath City, Talador > The Ring of Trials, Nagrand
	[4542] = { takeoff = { 30, 30, 40, 40 } }, -- Apexis Excavation, Spires of Arak > Exarch's Refuge, Talador
	[4543] = { takeoff = { 15, 30, 40 } }, -- Stormshield (Alliance), Ashran > Wildwood Wash, Gorgrond
	[4689] = { takeoff = { 40, 40, 40 } }, -- Bloodmaul Slag Mines, Frostfire Ridge > Throne of the Elements, Nagrand
	[4756] = { takeoff = { 30, 30 }, landing = { 30 } }, -- Shattrath City, Talador > Fort Wrynn (Alliance), Talador
	[4762] = { landing = { 40, 40, 30 } }, -- Shattrath City, Talador > Apexis Excavation, Spires of Arak
	[4787] = { takeoff = { 15, 25, 40, 40, 40 }, landing = { 40, 40 } }, -- Stormshield (Alliance), Ashran > Shattrath City, Talador
	[4788] = { landing = { 40, 40, 40, 30 } }, -- Shattrath City, Talador > Stormshield (Alliance), Ashran
	[4842] = { takeoff = { 30, 30, 40, 45 } }, -- Nivek's Overlook, Nagrand > Southport, Spires of Arak
	[4855] = { takeoff = { 30, 30 }, landing = { 30 } }, -- Yrel's Watch, Nagrand > Rilzit's Holdfast, Nagrand
	[5048] = { takeoff = { 15, 30, 40 } }, -- Lion's Watch, Tanaan Jungle > Aktar's Post, Tanaan Jungle
	[5049] = { takeoff = { 30, 30 }, landing = { 30, 25 } }, -- Lion's Watch, Tanaan Jungle > Vault of the Earth, Tanaan Jungle
	[5050] = { takeoff = { 15, 30, 40 } }, -- Lion's Watch, Tanaan Jungle > The Iron Front, Tanaan Jungle
	[5052] = { takeoff = { 15, 30, 40 }, landing = { 40, 30, 25 } }, -- The Iron Front, Tanaan Jungle > Aktar's Post, Tanaan Jungle
	[5053] = { takeoff = { 15, 30, 40 }, landing = { 40, 30, 25 } }, -- The Iron Front, Tanaan Jungle > Vault of the Earth, Tanaan Jungle
	[5054] = { takeoff = { 15, 30, 40 }, landing = { 40, 30, 25 } }, -- Aktar's Post, Tanaan Jungle > Vault of the Earth, Tanaan Jungle
	[5062] = { takeoff = { 15, 25, 30, 40 }, landing = { 40, 30 } }, -- The Iron Front, Tanaan Jungle > Lion's Watch, Tanaan Jungle
	[5063] = { takeoff = { 15, 25 }, landing = { 30 } }, -- Vault of the Earth, Tanaan Jungle > The Iron Front, Tanaan Jungle
	[5064] = { takeoff = { 15, 25, 30, 40 }, landing = { 40, 30 } }, -- Aktar's Post, Tanaan Jungle > The Iron Front, Tanaan Jungle
	[5065] = { takeoff = { 15, 25, 30, 40 }, landing = { 40, 30 } }, -- Vault of the Earth, Tanaan Jungle > Lion's Watch, Tanaan Jungle
	[5072] = { takeoff = { 15, 30, 40 }, landing = { 40, 30 } }, -- Zangarra, Talador > Vault of the Earth, Tanaan Jungle
	[5079] = { takeoff = { 15, 30, 40 }, landing = { 40, 30 } }, -- Bastion Rise, Gorgrond > The Iron Front, Tanaan Jungle
	[5090] = { landing = { 40, 30 } }, -- The Iron Front, Tanaan Jungle > Fort Wrynn (Alliance), Talador
	[5094] = { takeoff = { 15, 30, 40 }, landing = { 45, 40, 30 } }, -- Vault of the Earth, Tanaan Jungle > Zangarra, Talador
	[5108] = { takeoff = { 15, 30, 40, 45 }, landing = { 40, 30 } }, -- Sha'naari Refuge, Tanaan Jungle > Vault of the Earth, Tanaan Jungle
	[5111] = { takeoff = { 15, 35, 40 }, landing = { 25 } }, -- Malo's Lookout, Tanaan Jungle > Aktar's Post, Tanaan Jungle
	[5116] = { landing = { 45, 40, 30 } }, -- Sha'naari Refuge, Tanaan Jungle > Zangarra, Talador
	[5119] = { takeoff = { 15, 30, 40 }, landing = { 45, 40, 30 } }, -- Vault of the Earth, Tanaan Jungle > Malo's Lookout, Tanaan Jungle
	[5124] = { takeoff = { 15, 25, 40 } }, -- Malo's Lookout, Tanaan Jungle > Sha'naari Refuge, Tanaan Jungle
	[5360] = { takeoff = { 15 }, landing = { 20, 15, 15 } }, -- Lorlathil, Val'sharah > Challiane's Terrace, Azsuna
	[5361] = { takeoff = { 30, 30, 40 } }, -- Challiane's Terrace, Azsuna > Lorlathil, Val'sharah
	[5364] = { landing = { 30 } }, -- The Witchwood, Highmountain > Shipwreck Cove, Highmountain
	[5400] = { takeoff = { 15, 30, 40 }, landing = { 40, 20 } }, -- Ironhorn Enclave, Highmountain > Obsidian Overlook, Highmountain
	[5545] = { takeoff = { 15, 30 }, landing = { 30 } }, -- Felbane Camp, Highmountain > Sylvan Falls, Highmountain
	[5549] = { takeoff = { 15, 30, 40 }, landing = { 40, 30 } }, -- Shipwreck Cove, Highmountain > Felbane Camp, Highmountain
	[5551] = { landing = { 30 } }, -- Lorna's Watch, Stormheim > Ironhorn Enclave, Highmountain
	[5569] = { takeoff = { 15, 30 }, landing = { 30 } }, -- Sylvan Falls, Highmountain > Trueshot Lodge, Highmountain
	[5573] = { landing = { 40, 30 } }, -- Sylvan Falls, Highmountain > Felbane Camp, Highmountain
	[5737] = { takeoff = { 15, 30, 40 }, landing = { 30 } }, -- Dalaran > Shackle's Den, Azsuna
	[5820] = { takeoff = { 15, 30, 40 }, landing = { 40, 30, 20 } }, -- Lorna's Watch, Stormheim > Hafr Fjall, Stormheim
	[5821] = { landing = { 40, 30 } }, -- Hafr Fjall, Stormheim > Lorna's Watch, Stormheim
	[5842] = { takeoff = { 15, 30 }, landing = { 30 } }, -- Hafr Fjall, Stormheim > Dalaran
	[5843] = { takeoff = { 15, 30, 40 }, landing = { 30, 20 } }, -- Dalaran > Hafr Fjall, Stormheim
	[5845] = { takeoff = { 15, 30, 40 }, landing = { 30, 20 } }, -- Crimson Thicket, Suramar > Hafr Fjall, Stormheim
	[5867] = { takeoff = { 10, 15, 20 } }, -- Irongrove Retreat, Suramar > Sylvan Falls, Highmountain
	[5857] = { takeoff = { 10, 15, 20, 30, 40 }, landing = { 40, 40, 40, 40, 40, 30 } }, -- Meredil, Suramar > Dalaran
	[5890] = { takeoff = { 15, 20 }, landing = { 15, 15, 15 } }, -- Irongrove Retreat, Suramar > Lorlathil, Val'sharah
	[5891] = { takeoff = { 15 }, landing = { 25 } }, -- Lorlathil, Val'sharah > Irongrove Retreat, Suramar
	[5907] = { takeoff = { 20, 20, 30, 40 } }, -- Challiane's Terrace, Azsuna > Meredil, Suramar
	[5908] = { takeoff = { 10, 15, 20, 30 }, landing = { 40, 30, 20, 15, 15 } }, -- Meredil, Suramar > Challiane's Terrace, Azsuna
	[5971] = { landing = { 30, 20 } }, -- Meredil, Suramar > Irongrove Retreat, Suramar
	[6124] = { takeoff = { 15, 30, 40 } }, -- Dalaran > Deliverance Point, Broken Shore
	[6126] = { takeoff = { 30, 30 }, landing = { 40, 30 } }, -- Deliverance Point, Broken Shore > Aalgen Point, Broken Shore
	[6128] = { takeoff = { 30, 30, 40 } }, -- Aalgen Point, Broken Shore > Vengeance Point, Broken Shore
	[6466] = { takeoff = { 25, 25 }, landing = { 30, 15, 10 } }, -- Barbthorn Ridge, Drustvar > Fallhaven, Drustvar
	[6469] = { takeoff = { 15, 15, 25 }, landing = { 15 } }, -- Fallhaven, Drustvar > Barbthorn Ridge, Drustvar
	[6575] = { takeoff = { 25, 25 }, landing = { 25 } }, -- The Great Seal > Atal'Dazar, Zuldazar
	[6576] = { takeoff = { 25, 25 }, landing = { 25 } }, -- Atal'Dazar, Zuldazar > The Great Seal
	[6640] = { takeoff = { 15, 15, 25 } }, -- Kennings Lodge, Tiragarde Sound > Vigil Hill, Tiragarde Sound
	[6641] = { takeoff = { 25, 25 }, landing = { 25 } }, -- Vigil Hill, Tiragarde Sound > Kennings Lodge, Tiragarde Sound
	[6644] = { takeoff = { 15, 15, 25 }, landing = { 20 } }, -- Kennings Lodge, Tiragarde Sound > Bridgeport, Tiragarde Sound
	[6650] = { takeoff = { 20 }, landing = { 25, 15 } }, -- Bridgeport, Tiragarde Sound > Tol Dagor, Tiragarde Sound
	[6661] = { takeoff = { 25, 25 }, landing = { 20 } }, -- Tol Dagor, Tiragarde Sound > Bridgeport, Tiragarde Sound
	[6663] = { landing = { 25 } }, -- Roughneck Camp, Tiragarde Sound > Norwington Estate, Tiragarde Sound
	[6675] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Arom's Stand, Drustvar > Watchman's Rise, Drustvar
	[6677] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Watchman's Rise, Drustvar > Arom's Stand, Drustvar
	[6679] = { landing = { 25 } }, -- Fallhaven, Drustvar > Arom's Stand, Drustvar
	[6683] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Watchman's Rise, Drustvar > Whitegrove Chapel, Drustvar
	[6687] = { landing = { 25 } }, -- Fletcher's Hollow, Drustvar > Arom's Stand, Drustvar
	[6690] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Falconhurst, Drustvar > Arom's Stand, Drustvar
	[6717] = { landing = { 30, 20, 15 } }, -- Kennings Lodge, Tiragarde Sound > Freehold, Tiragarde Sound
	[6758] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Anyport, Drustvar > Watchman's Rise, Drustvar
	[6762] = { landing = { 25 } }, -- Anyport, Drustvar > Whitegrove Chapel, Drustvar
	[6763] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Whitegrove Chapel, Drustvar > Anyport, Drustvar
	[6767] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Scaletrader Post, Zuldazar > Nesingwary's Gameland, Zuldazar
	[6768] = { takeoff = { 15, 25 }, landing = { 25 } }, -- Atal'Gral, Zuldazar > Scaletrader Post, Zuldazar
	[6769] = { takeoff = { 25, 25 }, landing = { 25 } }, -- Nesingwary's Gameland, Zuldazar > Scaletrader Post, Zuldazar
	[6836] = { takeoff = { 20, 20, 30 }, landing = { 25, 15 } }, -- Brennadam, Stormsong Valley > The Amber Waves, Stormsong Valley
	[6837] = { takeoff = { 20, 20, 30 }, landing = { 25, 15 } }, -- The Amber Waves, Stormsong Valley > Brennadam, Stormsong Valley
	[6840] = { takeoff = { 15, 15, 25 }, landing = { 25, 15 } }, -- Tidecross, Stormsong Valley > Mildenhall Meadery, Stormsong Valley
	[6842] = { takeoff = { 15, 15, 20, 30 }, landing = { 25, 15 } }, -- Tidecross, Stormsong Valley > Brennadam, Stormsong Valley
	[6843] = { takeoff = { 15, 15, 25, 30 }, landing = { 25, 15 } }, -- Brennadam, Stormsong Valley > Tidecross, Stormsong Valley
	[6860] = { takeoff = { 20, 20, 30 }, landing = { 25, 15 } }, -- Fort Daelin, Stormsong Valley > Seekers Vista, Stormsong Valley
	[6861] = { takeoff = { 15, 15, 20, 30 }, landing = { 25, 15 } }, -- Tidecross, Stormsong Valley > Seekers Vista, Stormsong Valley
	[6876] = { takeoff = { 10, 15, 25, 35 }, landing = { 35, 25, 15 } }, -- Tortaka Refuge, Vol'dun > Vulture's Nest, Vol'dun
	[6880] = { takeoff = { 15, 15, 25, 35 }, landing = { 35, 25, 15 } }, -- Vulture's Nest, Vol'dun > Shatterstone Harbor, Vol'dun
	[6883] = { takeoff = { 15, 15, 25, 35 }, landing = { 35, 25, 15 } }, -- Shatterstone Harbor, Vol'dun > Sanctuary of the Devoted, Vol'dun
	[6932] = { takeoff = { 20, 20, 30 }, landing = { 25, 15 } }, -- Millstone Hamlet, Stormsong Valley > Roughneck Camp, Tiragarde Sound
	[6942] = { takeoff = { 25, 25 }, landing = { 25 } }, -- Castaway Encampment, Zuldazar > Atal'Gral, Zuldazar
	[6945] = { takeoff = { 25, 25 }, landing = { 25 } }, -- Seeker's Outpost, Zuldazar > Castaway Encampment, Zuldazar
	[6882] = { takeoff = { 10, 15, 25, 35 } }, -- Sanctuary of the Devoted, Vol'dun > Shatterstone Harbor, Vol'dun
	[6884] = { takeoff = { 10, 15, 25, 35 } }, -- Sanctuary of the Devoted, Vol'dun > Deadwood Cove, Vol'dun
	[6956] = { takeoff = { 15, 25 }, landing = { 25, 15 } }, -- Scaletrader Post, Zuldazar > Verdant Hollow, Zuldazar
	[6974] = { landing = { 25 } }, -- Deadwood Cove, Vol'dun > Mugamba Overlook, Zuldazar
	[6980] = { takeoff = { 15, 15, 25, 35 }, landing = { 25, 15 } }, -- Grimwatt's Crash, Nazmir > Vulture's Nest, Vol'dun
	[6982] = { takeoff = { 15, 25 }, landing = { 25, 15 } }, -- Veiled Grotto, Zuldazar > Xibala, Zuldazar
	[7071] = { takeoff = { 15, 25 } }, -- Whitegrove Chapel, Drustvar > Outrigger Post, Tiragarde Sound
	[7072] = { takeoff = { 15, 25 } }, -- Outrigger Post, Tiragarde Sound > Whitegrove Chapel, Drustvar
	[7073] = { takeoff = { 25, 25 }, landing = { 25 } }, -- Fletcher's Hollow, Drustvar > Vigil Hill, Tiragarde Sound
	[7170] = { takeoff = { 25, 25 }, landing = { 30, 20, 15 } }, -- Roughneck Camp, Tiragarde Sound > Barbthorn Ridge, Drustvar
	[7178] = { landing = { 20 } }, -- Norwington Estate, Tiragarde Sound > Bridgeport, Tiragarde Sound
	[7182] = { takeoff = { 20 }, landing = { 25, 15 } }, -- Bridgeport, Tiragarde Sound > Tradewinds Market, Tiragarde Sound
	[7280] = { landing = { 25 } }, -- Nesingwary's Gameland, Zuldazar > Fort Victory, Nazmir
	[7287] = { takeoff = { 15, 25 }, landing = { 30, 20, 20 } }, -- Fort Victory, Nazmir > Grimwatt's Crash, Nazmir
	[7290] = { takeoff = { 10, 15, 25, 35 }, landing = { 25 } }, -- Tortaka Refuge, Vol'dun > Redfield's Watch, Nazmir
	[7305] = { takeoff = { 25, 25 }, landing = { 25 } }, -- Proudmoore Keep, Tiragarde Sound > Mariner's Row, Tiragarde Sound
	[7312] = { takeoff = { 25, 25 }, landing = { 25 } }, -- Norwington Estate, Tiragarde Sound > Proudmoore Keep, Tiragarde Sound
	[7647] = { takeoff = {}, landing = {} }, -- Millstone Hamlet, Stormsong Valley > Overspark Expedition Camp, Mechagon
	[7744] = { takeoff = { 25, 35 }, landing = { 35 } }, -- Overspark Expedition Camp, Mechagon > Whitegrove Chapel, Drustvar
	[7745] = { takeoff = { 15, 25 }, landing = { 25, 15 } }, -- Whitegrove Chapel, Drustvar > Overspark Expedition Camp, Mechagon
	[7916] = { landing = { 30 } }, -- Oribos > Pridefall Hamlet, Revendreth
	[7917] = { takeoff = { 15, 25 }, landing = { 25, 25 } }, -- Pridefall Hamlet, Revendreth > Oribos
	[8012] = { takeoff = { 15, 30 }, landing = { 25, 25 } }, -- Aspirant's Rest, Bastion > Oribos
	[8013] = { takeoff = { 25, 25, 25 }, landing = { 25 } }, -- Oribos > Aspirant's Rest, Bastion
	[8318] = { landing = { 25 } }, -- Oribos > Theater of Pain, Maldraxxus
	[8319] = { takeoff = { 15, 25 } }, -- Theater of Pain, Maldraxxus > Oribos
	[8431] = { takeoff = { 15, 25, 25 }, landing = { 25 } }, -- Oribos > Tirna Vaal, Ardenweald
	[8432] = { takeoff = { 10, 25 }, landing = { 25, 25 } }, -- Tirna Vaal, Ardenweald > Oribos
	[8557] = { takeoff = { 25, 35 }, landing = { 25 } }, -- Oribos > Tazavesh, the Veiled Market
	[8558] = { takeoff = { 25 }, landing = { 25 } }, -- Tazavesh, the Veiled Market > Oribos
	[8653] = { takeoff = { 25, 25, 35 }, landing = { 40, 30, 25 } }, -- Pilgrim's Grace, Zereth Mortis > Faith's Repose, Zereth Mortis
	[8655] = { takeoff = { 25, 30, 40 }, landing = { 40, 35 } }, -- Pilgrim's Grace, Zereth Mortis > Haven, Zereth Mortis
	[8673] = { takeoff = { 30 } }, -- Antecedent Isle, Zereth Mortis > Zovaal's Grasp, Zereth Mortis
	[8674] = { takeoff = { 30 } }, -- Zovaal's Grasp, Zereth Mortis > Antecedent Isle, Zereth Mortis
	[9353] = { takeoff = { 25 }, landing = { 25 } }, -- Dragonscale Camp, Zaralek Cavern > Loamm, Zaralek Cavern
	[9354] = { takeoff = { 25, 25 } }, -- Valdrakken, Thaldraszus > Cascades Canyon, Ohn'ahran Plains
	[9356] = { landing = { 25 } }, -- The Throughway, Zaralek Cavern > Loamm, Zaralek Cavern
	[9374] = { takeoff = { 25, 25 } }, -- Dragonscale Camp, Zaralek Cavern > Old Loamm Road, Zaralek Cavern
	[9375] = { takeoff = { 25, 25 } }, -- Dragonscale Camp, Zaralek Cavern > Lookout Breach, Zaralek Cavern
	[9376] = { landing = { 25 } }, -- Old Loamm Road, Zaralek Cavern > Dragonscale Camp, Zaralek Cavern
	[9590] = { takeoff = { 18.75, 25, 37.5 }, landing = { 31.25 } }, -- Weaver's Lair, Azj-Kahet > Faerin's Advance, Azj-Kahet
	[9591] = { takeoff = { 30, 30, 40 }, landing = { 40, 25 } }, -- Faerin's Advance, Azj-Kahet > Weaver's Lair, Azj-Kahet
	[9618] = { takeoff = {} }, -- Dornogal, Isle of Dorn > Freywold Village, Isle of Dorn
	[9622] = { takeoff = {} }, -- Rambleshire, Isle of Dorn > Durgaz Cabin, Isle of Dorn
	[9628] = { takeoff = {} }, -- Durgaz Cabin, Isle of Dorn > Rambleshire, Isle of Dorn
	[9629] = { takeoff = {} }, -- Rambleshire, Isle of Dorn > Dornogal, Isle of Dorn
	[9630] = { takeoff = {} }, -- Dornogal, Isle of Dorn > Rambleshire, Isle of Dorn
	[9631] = { takeoff = {} }, -- Durgaz Cabin, Isle of Dorn > Dornogal, Isle of Dorn
	[9632] = { takeoff = {} }, -- Dornogal, Isle of Dorn > Durgaz Cabin, Isle of Dorn
	[9672] = { takeoff = { 20, 35 } }, -- Dunelle's Kindness, Hallowfall > Mereldar, Hallowfall
	[9673] = { takeoff = { 20, 35 } }, -- Dunelle's Kindness, Hallowfall > Hillhelm Family Farm, Hallowfall
	[9688] = { takeoff = { 30, 40, 40 } }, -- Dunelle's Kindness, Hallowfall > The Aegis Wall, Hallowfall
	[9751] = { takeoff = { 20, 40 } }, -- Gundargaz, The Ringing Deeps > Dornogal, Isle of Dorn
	[9753] = { takeoff = { 20, 30 } }, -- Gundargaz, The Ringing Deeps > Camp Murroch, The Ringing Deeps
	[9754] = { landing = { 25 } }, -- Gundargaz, The Ringing Deeps > Shadowvein Point, The Ringing Deeps
	[9755] = { takeoff = { 18.75, 31.25 } }, -- Shadowvein Point, The Ringing Deeps > Gundargaz, The Ringing Deeps
	[9760] = { takeoff = { 18.75, 37.5 }, landing = { 37.5, 31.25 } }, -- Gundargaz, The Ringing Deeps > Dunelle's Kindness, Hallowfall
	[9764] = { takeoff = { 18.75, 37.5 }, landing = { 37.5, 31.25 } }, -- Gundargaz, The Ringing Deeps > The Aegis Wall, Hallowfall
	[11197] = { takeoff = { 30, 30, 40 }, landing = { 40, 30 } }, -- Har'mara, Harandar > The Den, Harandar
	[11198] = { takeoff = { 30, 30, 40 }, landing = { 40, 30 } }, -- The Den, Harandar > Har'mara, Harandar
	[11199] = { takeoff = { 30, 30, 30, 40 }, landing = { 40, 30 } }, -- Har'mara, Harandar > Har'kuai, Harandar
	[11200] = { takeoff = { 30, 30, 40 }, landing = { 40, 30 } }, -- Har'kuai, Harandar > Har'mara, Harandar
}

---@diagnostic expect-next-line: deprecated
lib.SetSimulation(sim, MINOR)
