local _, ns = ...

ns.Tuning = {
  HUB_RADIUS_YD = 150,
  RIGHT_HERE_YD = 300,
  SOON_LEVELS = 2,
  -- A quest more than this many levels above the player is never offered (not in the log).
  MAX_LEVELS_ABOVE = 4,
  DEFAULT_ZONE_YARDS = { 3000, 2000 },
  HUB_BONUS = 0.25,
  HUB_BONUS_CAP = 1.0,
  TRAVEL_XP_PER_YD = 0.2,
  CONTINENT_CHANGE_XP = 4000,
  -- A zone's score counts its trip at this many times Travel's cost (1.8.0). The playthroughs of
  -- every race and class (tools/playthrough.lua, docs: playthrough-2026-12-09) reach level 60
  -- sooner the dearer a change of zone is, with little more to gain above 6: 1 gives 87.6 model
  -- hours, 2 83.9, 4 77.4, 8 73.7. The model walks everywhere, so its trips are slower than a
  -- player's with flight paths: 4, not the model's best.
  ZONE_TRAVEL_WEIGHT = 4,
  -- Class training (1.8.0, Engine/Training.lua): new skills come every TRAIN_EVERY_LEVELS levels from
  -- TRAIN_FIRST_LEVEL (Classic's even levels; Forever's own are not checked in game). A trainer
  -- within TRAIN_NEAR_YARDS is visited when training is due (a city's from anywhere in the city);
  -- once TRAIN_OVERDUE_LEVELS levels of skills wait, any trainer of the zone.
  TRAIN_FIRST_LEVEL = 4,
  TRAIN_EVERY_LEVELS = 2,
  TRAIN_NEAR_YARDS = 250,
  TRAIN_OVERDUE_LEVELS = 4,
  -- Selling and repairing (1.11.0, Engine/Vendoring.lua): a vendor is due with VENDOR_BAGS_FREE
  -- free bag slots or fewer, one who repairs with the most worn piece at VENDOR_DURABILITY of its
  -- durability or less. One within VENDOR_NEAR_YARDS is visited (a city's from anywhere in the
  -- city); once it is urgent, any of the zone. To sell, a vendor who repairs is preferred when it
  -- is at most VENDOR_REPAIRER_EXTRA yards farther.
  VENDOR_BAGS_FREE = 4,
  VENDOR_BAGS_URGENT = 1,
  VENDOR_DURABILITY = 0.3,
  VENDOR_DURABILITY_URGENT = 0.1,
  VENDOR_NEAR_YARDS = 250,
  VENDOR_REPAIRER_EXTRA = 80,
  -- A creature that is hard to come by (Data/Spawns.lua's rares) is named when the way passes
  -- within ALONG_RARE_YD of where it stands (the others: ALONG_YD of the objective's point).
  ALONG_RARE_YD = 150,
  -- A finished quest is handed in by the way when its place lies within ALONG_TURNIN_YD of the
  -- way ahead, or of the player (1.11.1).
  ALONG_TURNIN_YD = 150,
  -- Anywhere on the character's map counts too (1.12.0); the section shows at most
  -- ALONG_TURNIN_LINES hand-ins, beside the ALONG_LINES of the others.
  ALONG_TURNIN_LINES = 3,
  -- The forecast of the zones ahead (Engine/Forecast.lua) counts this much XP from creatures for
  -- each quest XP point: quests are about half of a character's XP (the playthroughs' model).
  FORECAST_KILL_SHARE = 1,
  ELITE_SOLO_FACTOR = 0.5,
  MAX_ZONES = 3,
  HERE_MIN_QUESTS = 2,
  -- The section's line on why the guide leaves the player's zone (1.1.1) names the level at which
  -- a later quest there turns yellow when it is at most this many levels above the player's.
  MORE_AT_LEVELS = 2,
  -- Level fit: a zone's score counts its yellow and green quests at these weights (a complete
  -- quest of another colour counts at 1). Orange quests are not recommended at all.
  FIT_WEIGHT = { yellow = 1.0, green = 0.8 },
  -- Green before grey (0.9.0): a zone's score adds this times its expiring value, the XP its
  -- quests lose at the player's next level (each quest's XP x XP.loss). Chosen with the
  -- two-zone simulation in the 0.9.0 Task 2 report: it changes the top zone only where doing
  -- the expiring zone first pays in XP per hour.
  ZONE_GREEN_URGENCY = 0.6,
  -- turnin and class sections are unlimited
  SECTION_LIMITS = { here = 6, chains = 4, next = 3, later = 12 },
  LINK_XP = { walk = 0, boat = 500, zeppelin = 500, tram = 300, portal = 200, flight = 300 },
  -- The zone route's next stop: a ready hub scores the weights of its ready actions over
  -- (its distance in yards + ROUTE_NEAR_YD); the best score wins. So 3 objectives 400 yd away
  -- go before 1 at 150 yd, while 3 at 3000 yd do not.
  ROUTE_WEIGHT = { objective = 1.0, turnin = 1.0, pickup = 0.5 },
  ROUTE_NEAR_YD = 150,
  -- A quick quest (1.3.1, Route.quick): its turn-in and every objective point within this of its
  -- giver. It is done and handed in right after its pickup. Un'Goro's Uncanny Crystal: the crystal
  -- 200 yd from Torwa Pathfinder, who takes it back.
  ROUTE_QUICK_YD = 250,
  -- The book's main page shows a zone route's first this many steps ("Your route").
  ROUTE_SHOWN_STEPS = 8,
  -- "Collect … along the way" (1.1.0, the owner): an objective of the log gathered from objects
  -- whose point lies within ALONG_YD of the way ahead (Engine/Along.lua); the section shows at most
  -- ALONG_LINES of them under the step's lines, and makes them again once the player has walked
  -- ALONG_AGAIN_YD on the way (the ones passed go).
  ALONG_YD = 60,
  ALONG_LINES = 2,
  ALONG_AGAIN_YD = 30,
  -- A result the events ask for (Core/Advisor.lua, 1.12.0): the last recommendation stands while
  -- what it was decided from is the same and the character is within RESULT_REUSE_YD of where it
  -- was made; a place within RESULT_STILL of a map unit counts as the same place.
  RESULT_REUSE_YD = 150,
  RESULT_STILL = 0.5,
  -- An objective whose objects (Data/Spawns.lua, 1.4.0) number ALONG_WIDE_MIN or more on a map and
  -- spread ALONG_WIDE_SPREAD % of it or more on either axis stands all over that zone: the section
  -- lists it under "All the time" while the player is there (Un'Goro's Power Crystals: 64 kept of
  -- 148 spawns, 70 % across), and the along lines leave it out there.
  ALONG_WIDE_MIN = 8,
  ALONG_WIDE_SPREAD = 30,
  -- A timed quest (1.1.0): the section warns ("Timed: about 6 min needed, 1 min left") when the
  -- route needs more than this share of its time left, in the route's own seconds (the cost model
  -- below: travel and ROUTE_ACTION_S per action), so a slow kill still leaves room.
  TIMED_WARN_SHARE = 0.8,
  -- The guide follows the plan in order (0.9.0 Task 2c): progress never re-plans, and neither does
  -- where the player walks inside the plan's zone (1.0.0, the owner: the route stays "unless you
  -- move away significantly, like another zone"; "Recalculate route" plans from where they
  -- stand). Another zone on ROUTE_OFF_RESULTS advisor results in a row does (a cave's or a
  -- building's map under the zone counts as the zone, read on the zone's map: Adapter.spot); two
  -- results in a row keep one stray result (a border crossed and crossed back) from re-planning.
  -- Away from the zone, off the way its legs lead there on ROUTE_OFF_RESULTS results in a row makes
  -- the legs again from where the player stands (0.9.0 Task 3; the trip goes on, 1.2.0): more than
  -- ROUTE_OFF_YD, or ROUTE_LEG_OFF_SHARE of the way's straight length, off it. 400 yd is about a
  -- minute's run (Tuning.JOURNEY.WALK_YDS). A long walk between two rides bends with its roads
  -- (Tanaris to Ratchet: 6000 yd, one spot on the road 450 yd off the straight line); the share
  -- keeps a walk 20 % longer than straight on the way. Not checked in game yet.
  ROUTE_OFF_YD = 400,
  ROUTE_OFF_RESULTS = 2,
  ROUTE_LEG_OFF_SHARE = 0.2,
  -- The zone route's optimizer (RouteImprove, 0.9.0 Task 2b) minimizes the time to clear the
  -- zone: travel at JOURNEY.WALK_YDS plus ROUTE_ACTION_S per action (pickup, objective, turn-in),
  -- the cost model tools/route-eval.lua replays. A re-plan's kept step 1 (the step the player is
  -- doing, 0.9.0 Task 2f) stays; without one step 1 is free too.
  ROUTE_ACTION_S = 30,
  -- The route's value check (Route lowValue, 1.7.0): a quest the route would pick up is left out
  -- when its XP per second of the travel and actions it adds is below this share of the whole
  -- route's XP per second.
  ROUTE_VALUE_MIN_SHARE = 0.5,
  -- The XP to go from a level to the next: XP_TO_LEVEL[L] takes level L to L + 1, and 60, one
  -- past the table, is the cap. The Classic (patch 1.x) 1-60 table, from warcraft.wiki.gg
  -- "Experience to level" (its Vanilla / Classic table), read 2026-11-30. WoW Forever's own table
  -- is not checked in game (UnitXPMax at each level would). The data has no such table. Estimate and
  -- tools/route-eval.lua use it.
  -- The optimised route (Engine/Guided.lua) leaves for a dungeon only when its quests are worth
  -- this much of a level at the dungeon's best level (1.10.0).
  ROUTE_DUNGEON_MIN_WORTH = 0.3,
  -- The optimised route does a zone's steps in one visit (1.11.0, Guided scanOnce): the steps in
  -- the zone of every part that begins at most ROUTE_MERGE_AHEAD levels above the character; a
  -- quest from such a part only when it is at most ROUTE_MERGE_QUEST_ABOVE levels above them and
  -- the log holds fewer than ROUTE_MERGE_LOG_MAX quests (the game lets a character carry 35: the
  -- owner's dump of 2026-12-13 held 33).
  -- While the optimised route waits for a level, a zone other than the character's and the
  -- route's next is travelled to only for at least this many quests (1.11.0).
  FILL_MIN_QUESTS = 2,
  ROUTE_MERGE_AHEAD = 1,
  ROUTE_MERGE_QUEST_ABOVE = 2,
  ROUTE_MERGE_LOG_MAX = 25,
  XP_TO_LEVEL = {
    400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600,                           -- 1-10
    8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200,                -- 11-20
    25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,               -- 21-30
    50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700,               -- 31-40
    95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500,      -- 41-50
    153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800,             -- 51-59
  },
  -- A dungeon run's kill XP (Engine/Estimate.lua, 1.1.0 ruling): a member of a group of 5 gets
  -- this share of each kill's solo XP. Classic splits a kill's XP among the group with a group
  -- bonus: 5 members of one level share 1.4 x the solo XP, 1.4 / 5 = 0.28 each (warcraft.wiki.gg
  -- "Mob experience", its group bonus). Summing solo XP would overstate it about 3.6 times.
  -- Forever's own split is not checked in game.
  DUNGEON_PARTY_SHARE = 0.28,
  -- A dungeon run kills this share of a full clear (groups never clear everything): the owner's
  -- rule in the 1.1.0 spec (Engine/Estimate.lua).
  DUNGEON_KILL_SHARE = 0.9,
  -- A route with step 1 free (a fresh plan, or one made again off the route) starts at the ready
  -- step nearest to the player unless the optimizer's order is at least this many seconds faster
  -- than the best order that starts there (0.9.0 Task 2f ruling). The owner: "I hadn't even
  -- finished the quest I was doing, the one right next to me": the route never walks away from a
  -- step beside the player to save a few seconds.
  ROUTE_FIRST_GAIN_S = 60,
  -- In game the search runs in slices, one per frame, of at most ROUTE_IMPROVE_SLICE_MS, and
  -- ROUTE_IMPROVE_MAX_MS in all.
  ROUTE_IMPROVE_MAX_MS = 60,
  ROUTE_IMPROVE_SLICE_MS = 8,
  -- Hard stop that needs no clock: the search evaluates at most this many moves (a replay of the
  -- route is charged as the moves it costs about the same time as); about 45 ms interpreted
  -- (luajit -joff) on the densest zone, Riverglades. Moves the quest order rules out are skipped
  -- and not counted.
  ROUTE_IMPROVE_MAX_EVALUATED = 60000,
  ROUTE_IMPROVE_MIN_GAIN_YD = 1,
  -- The search starts twice: from the greedy route, and from it with its first STAGE_STEPS steps
  -- held (Route's weighed choices, the plan before 0.9.0) until a local optimum, then freed. A
  -- local optimum is kicked (up to KICK_MOVES random moves of short runs, out of KICK_TRIES tries,
  -- from a generator seeded with SEED: the same route every time) and searched again; the search
  -- ends after MAX_KICKS kicks in a row find no shorter route.
  ROUTE_IMPROVE_STAGE_STEPS = 8,
  ROUTE_IMPROVE_MAX_KICKS = 30,
  ROUTE_IMPROVE_KICK_MOVES = 3,
  ROUTE_IMPROVE_KICK_TRIES = 20,
  ROUTE_IMPROVE_SEED = 12345,
  -- The Turn-in journey (0.7.0), costs in seconds. WALK_YDS: a running player's yards per
  -- second, the floor of TravelMemory.speed(). A flight costs its straight line times
  -- FLIGHT_DETOUR at FLIGHT_YDS, plus FLIGHT_OVERHEAD_S (take-off and landing). LINK_S: a zone
  -- link's ride, the wait included. HEARTH_S: the Hearthstone's cast and loading screen; it is
  -- used only when it saves at least HEARTH_MIN_GAIN_S. EPS_S: the seconds a 2-opt move, an
  -- order or a Hearthstone choice must win by (Journey and JourneyOrder). MAX_2OPT_MOVES: the
  -- moves one 2-opt run of today's order may evaluate (a hard stop with no clock). The fastest
  -- order (0.9.0 Task 2d, Engine/JourneyOrder.lua): exact up to EXACT_MAX stops. The dynamic program's two tables
  -- hold 2 x 2^n x n numbers, the most garbage of a plan: at 10 stops a plan makes at most 385 KB
  -- under PUC Lua 5.5, which packs an array slot in 9 bytes; WoW's Lua 5.1 takes 16 (its TValue),
  -- so about 0.6 MB there. 11 stops would be 0.7 MB under 5.5 and about 1.15 MB in WoW (measured
  -- with tools/journey-eval.lua --perf). Above it a search of at most SEARCH_MOVES evaluated moves
  -- (about 105 ms interpreted), kicked until SEARCH_KICKS kicks in a row find nothing faster (it
  -- then matched the exact order on every evaluator case of 11 to 16 stops, and a search 125
  -- times longer on 17 to 24). SWIM_YDS: the swim speed when the client
  -- gives none (an unbuffed character's, GetUnitSpeed's fourth return). SWIM_EFFORT: a swim's
  -- seconds count this many times when the journey picks its way (time and effort: the owner
  -- swims only when it is clearly faster); the minutes it says are the swim's own. ARRIVE_YDS: a
  -- ride whose landing point is this close has landed (Journey.landed). BOARD_YDS: the zone route's
  -- ride is boarded once the player stands this close to its dock (the guide's waypoint there is
  -- cleared on arrival within about 40 yd; Core/PlanLegs.lua), and the guide then points ahead.
  JOURNEY = {
    WALK_YDS = 7,
    FLIGHT_YDS = 32,
    FLIGHT_DETOUR = 1.25,
    FLIGHT_OVERHEAD_S = 20,
    LINK_S = { boat = 300, zeppelin = 300, tram = 90, portal = 10 },
    HEARTH_S = 25,
    HEARTH_MIN_GAIN_S = 60,
    MAX_2OPT_MOVES = 5000,
    EPS_S = 1e-3,
    EXACT_MAX = 10,
    SEARCH_MOVES = 400000,
    SEARCH_KICKS = 200,
    SWIM_YDS = 4.72,
    SWIM_EFFORT = 1.5,
    ARRIVE_YDS = 150,
    BOARD_YDS = 50,
  },
  -- The way on the map (0.10.0): the walk over the walk graph from the player to the guide's
  -- waypoint (Engine/WalkRoute.lua). World yards.
  WAY = {
    -- Each end joins up to SNAP_NODES graph nodes within SNAP_YD by a straight leg; with none in
    -- reach there is no way.
    SNAP_YD = 40,
    SNAP_NODES = 4,
    -- No way is looked for past MAX_WAY_YD straight (D), and none is drawn when the walk found is
    -- longer than CAP_FACTOR x D + CAP_YD: water or a lift most likely lies between.
    MAX_WAY_YD = 5000,
    CAP_FACTOR = 4,
    CAP_YD = 500,
    -- The search keeps to the box of the two ends widened by SCOPE_YD and ends with no way when it
    -- would reach more than NODE_BUDGET nodes (so it expands no more either): a way that needs
    -- more shows nothing. A node reached costs about 136 bytes in WoW's Lua 5.1 (6 arrays of
    -- 16-byte slots and a 40-byte hash node), and the arrays grow by powers of two: the spec's
    -- 40,000 would peak near 8.9 MB, over the owner's 5 MB; 15,000 peaks near 2.2 MB (16,384
    -- slots). Synthetic 3,000-yd searches reach 2-6 K nodes, 4,900-yd ones about 12.5 K (0.10.0
    -- Task 2); on the shipped data a 3,600-yd way reaches about 4.5 K (tools/way-eval.lua).
    -- In game the search runs in slices (Scheduler:addJob) that end once SLICE_MS have passed.
    -- The clock is read every 100 expanded nodes (RouteImprove's CHECK_EVERY), some 1.5 ms of
    -- them on the shipped data interpreted, so 6 keeps a slice within about 8 ms (measured
    -- 7.8-8.1 ms at the longest under luajit -joff and Lua 5.5; with 8 they ran to 10 ms).
    SCOPE_YD = 600,
    NODE_BUDGET = 15000,
    SLICE_MS = 6,
    -- The road (1.4.0, the owner: "breadcrumbsi na mapi bi trebali fakat pratit maksimalno cestu, a
    -- ne te vodit putevima koji su cudni i nekad neprohodni"): an edge's cost factor by its road
    -- class (Engine/WalkGraph.lua: 0 all road, to 3 none). A walk off the road counts 2.5 times its
    -- yards (0.10.0: 1.6), so the way keeps to the road unless the road goes 2.5 times as far.
    ROAD_FACTORS = { [0] = 1.0, 1.5, 2.0, 2.5 },
    -- Avoidance (the owner, 2026-12-03 01:50: "Zaobilazi"). Walking on from a node of the other
    -- faction's town costs HOSTILE_FACTOR times more, and from a node of an area DANGER_LEVELS or
    -- more levels above the player DANGER_FACTOR times more (the larger when both). A cost, never
    -- a block: with no way round, the way still goes through. 3.75 = 1.5 x 2.5, the off-road
    -- factor (0.10.0: 2.4 = 1.5 x 1.6): a town's road runs through it, so a way round off the road is
    -- taken while it is up to 1.5 times the stretch through on the road; on like ground, up to 3.75
    -- times.
    HOSTILE_FACTOR = 3.75,
    DANGER_FACTOR = 3.75,
    DANGER_LEVELS = 5,
    -- Smoothing: an open node's block and its 8 neighbours are walkable on its layer, so the
    -- square of OPEN_YD around the node is (a block's narrowest: 3 cells of 7.96 yd). A cut
    -- that stays in such squares of one layer replaces the points it skips.
    OPEN_YD = 23,
    -- Progress: the way's start moves to the player's place on the nearest of the next AHEAD
    -- segments; within DONE_YD of the target the way ends (the game's waypoint goes at ~40 yd).
    AHEAD = 16,
    DONE_YD = 10,
    -- The compass (1.3.0, UI/Compass.lua): while a way is drawn and the player is within OFF_YD
    -- of its start, the arrow aims at the way's point COMPASS_AHEAD_YD along it from there, not
    -- straight at the target. 40: a turn of the way shows some 5 s ahead on foot (7 yd/s) and 3 s
    -- mounted; it is well past the walk graph's node spacing (8-24 yd) and the start's lag between
    -- progress steps (PROGRESS_S: some 3.5 yd mounted), so the arrow keeps steady over the way's
    -- small bends, and short enough to follow a switchback's legs rather than cut across them.
    -- Within 40 yd of the target the compass hides anyway (MapPins.ARRIVAL_YARDS).
    COMPASS_AHEAD_YD = 40,
    -- At an objective's area (1.5.0): the compass says what to do there until the player is this
    -- far from its point (an area's mobs spread round it).
    COMPASS_AREA_YD = 150,
    -- When the way is looked for (Core/Way.lua): the guide's target and the player's place are
    -- checked every CHECK_S, the progress every PROGRESS_S. A new target, a new continent,
    -- leaving an instance or a jump of more than JUMP_YD between two checks (the Hearthstone, a
    -- portal, a taxi landing) looks again; so does being more than OFF_YD off the way on
    -- OFF_CHECKS checks in a row, at most every AGAIN_S. With no way (none was found, or the way
    -- ended), going RETRY_YD from where that was settled looks again, at most every AGAIN_S: a
    -- target too far at first comes into reach.
    CHECK_S = 1,
    PROGRESS_S = 0.25,
    JUMP_YD = 100,
    OFF_YD = 30,
    OFF_CHECKS = 2,
    AGAIN_S = 2,
    RETRY_YD = 100,
    -- The dots, in screen pixels so a zoom keeps them even: one every MAP_DOT_PX on the world
    -- map, MAP_DOT_SIZE_PX wide, at most MAP_MAX_DOTS; one every MINIMAP_DOT_PX on the minimap,
    -- at most MINIMAP_MAX_DOTS.
    MAP_DOT_PX = 12,
    MAP_DOT_SIZE_PX = 6,
    MAP_MAX_DOTS = 200,
    MINIMAP_DOT_PX = 10,
    MINIMAP_MAX_DOTS = 48,
    -- The Turn-in journey's walking legs on the world map (1.3.0, Core/JourneyWalks.lua): at most
    -- LEG_MAX legs searched are kept, a walk of at most LEG_POINTS points each (a longer one is
    -- thinned evenly). A found way has a point every 30 yd or so (tools/way-eval.lua: 135 points
    -- for 4,200 yd), so 256 hold some 7,500 yd; all of them take at most about 100 KB.
    LEG_MAX = 12,
    LEG_POINTS = 256,
  },
}
