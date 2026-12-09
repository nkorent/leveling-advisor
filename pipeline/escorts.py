"""Escort quests: the player walks an NPC somewhere and keeps it alive (1.7.0; the engine skips them
unless they give a rare reward, Engine/Candidates.lua).

Hand-verified list (2026-12-09) from the quests' objective texts on outof.games. No data field says
"escort": QuestieDB's questFlags PARTY_ACCEPT with specialFlags 2 also marks talks, waits and
discoveries (Un'Goro's pylons among them), so the flags were only the starting point. A defence on the
spot (Protect Kanati Greycloud, Death From Below) is not an escort here: it has no walk.
"""

ESCORT_IDS = frozenset({
    # Era
    155, 219, 309, 435, 648, 660, 665, 731, 836, 863, 898, 938, 945, 976, 994, 995, 1144, 1222, 1270,
    1393, 1440, 1560, 2078, 2742, 2767, 2845, 2904, 3367, 3525, 4121, 4245, 4261, 4322, 4491, 4770,
    4901, 4904, 5203, 5321, 5821, 5943, 5944, 6132, 6403, 6482, 6523, 6544, 6641,
    # new in Forever
    87491, 91696, 93125, 93585, 94556, 94969, 95056, 96204, 96811, 97331, 99435,
})
