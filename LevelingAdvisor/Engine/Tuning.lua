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
  ELITE_SOLO_FACTOR = 0.5,
  MAX_ZONES = 3,
  HERE_MIN_QUESTS = 2,
  -- Level fit: a zone's score counts its yellow and green quests at these weights (a complete
  -- quest of another colour counts at 1). Orange quests are not recommended at all.
  FIT_WEIGHT = { yellow = 1.0, green = 0.8 },
  -- turnin and class sections are unlimited
  SECTION_LIMITS = { here = 6, chains = 4, next = 3, later = 12 },
  LINK_XP = { walk = 0, boat = 500, zeppelin = 500, tram = 300, portal = 200, flight = 300 },
  -- The zone route's next stop: a ready hub scores the weights of its ready actions over
  -- (its distance in yards + ROUTE_NEAR_YD); the best score wins. So 3 objectives 400 yd away
  -- go before 1 at 150 yd, while 3 at 3000 yd do not.
  ROUTE_WEIGHT = { objective = 1.0, turnin = 1.0, pickup = 0.5 },
  ROUTE_NEAR_YD = 150,
  -- A re-plan keeps the current target while it is ready unless another stop scores this many
  -- times more (hysteresis: one kill elsewhere does not switch the target mid-grind).
  ROUTE_SWITCH_GAIN = 1.25,
  -- The book's main page shows a zone route's first this many steps ("Your route"). They
  -- keep the weighed greedy order (each the best next stop from the one before);
  -- the improver shortens only the steps after them.
  ROUTE_SHOWN_STEPS = 8,
  ROUTE_IMPROVE_MAX_PASSES = 8,
  ROUTE_IMPROVE_MAX_MS = 3,
  -- Hard stop that needs no clock: the improver evaluates at most this many moves over all
  -- passes, about 8.5 ms interpreted (luajit -joff) on the busiest synthetic zone, 232 steps
  -- (about 2 ms with JIT). Moves the quest order rules out are skipped and not counted.
  -- ROUTE_IMPROVE_MAX_MS is what limits in-game time.
  ROUTE_IMPROVE_MAX_EVALUATED = 10000,
  ROUTE_IMPROVE_MIN_GAIN_YD = 1,
}
