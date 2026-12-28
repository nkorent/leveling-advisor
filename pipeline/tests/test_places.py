"""pipeline/places.py: where a quest's objectives are done, from QuestieDB's spawns (1.15.0)."""
from pipeline.places import SpawnIndex, place_points, spot


def _spawns(map_id, *points):
    return [{"map_id": map_id, "x": x, "y": y} for x, y in points]


CAMP = [(50.0, 50.0), (50.5, 50.2), (50.2, 50.6), (49.8, 50.3), (50.4, 49.7)]      # five together
PAIR = [(20.0, 20.0), (20.3, 20.2)]                                               # two together
LONE = [(80.0, 80.0)]


def test_spot_is_the_densest_spawn_without_an_anchor():
    assert spot([]) is None
    assert spot(LONE + CAMP) in CAMP
    assert spot([(10.0, 10.0)]) == (10.0, 10.0)


def test_spot_takes_the_dense_place_nearest_the_anchor_and_never_a_thin_one():
    # the pair has 2 of the camp's 5 neighbours (0.4): dense enough, and it is nearer the giver
    assert spot(CAMP + PAIR + LONE, anchor=(18.0, 18.0)) in PAIR
    # the lone spawn (1 of 5) is not, however near the giver stands
    assert spot(CAMP + LONE, anchor=(80.0, 80.0)) in CAMP


def test_spot_is_always_a_real_spawn():
    two_camps = [(10.0, 10.0), (10.2, 10.1), (90.0, 90.0), (90.2, 90.1)]
    assert spot(two_camps) in two_camps


def test_a_point_moves_to_where_its_creature_stands():
    index = SpawnIndex({7: _spawns(1, *(LONE + CAMP))}, {})
    points = [{"map_id": 1, "x": 80.0, "y": 80.0, "objective": 1}]
    out, counts = place_points(points, [{"kind": "npc", "id": 7}], index, {}, None, [1])
    assert counts == {"moved": 1, "added": 0, "named": 0, "events": 0}
    assert (out[0]["x"], out[0]["y"]) in CAMP and out[0]["objective"] == 1
    assert points[0]["x"] == 80.0                    # the input is not changed


def test_a_point_stays_when_it_is_no_spawn_two_things_stand_there_or_the_spawns_are_few():
    at = [{"map_id": 1, "x": 80.0, "y": 80.0, "objective": 1}]
    off = [{"map_id": 1, "x": 70.0, "y": 70.0, "objective": 1}]
    one = SpawnIndex({7: _spawns(1, *(LONE + CAMP))}, {})
    assert place_points(off, [], one, {}, None, [1])[0] == off
    shared = SpawnIndex({7: _spawns(1, *(LONE + CAMP))}, {9: _spawns(1, *LONE)})
    assert place_points(at, [], shared, {}, None, [1])[0] == at
    few = SpawnIndex({7: _spawns(1, (80.0, 80.0), (10.0, 10.0))}, {})
    assert place_points(at, [], few, {}, None, [1])[0] == at


def test_an_objective_without_a_point_gets_one_on_the_quests_maps_only():
    index = SpawnIndex({7: _spawns(1, *CAMP) + _spawns(2, (5.0, 5.0))}, {30: _spawns(1, *PAIR)})
    objectives = [{"kind": "npc", "id": 7}, {"kind": "item", "id": 500}, {"kind": "npc", "id": 8},
                  {"kind": "item", "id": 501, "first": True}]
    items = {500: {"npc_drops": [], "object_drops": [30]}, 501: {"npc_drops": [7]}}
    out, counts = place_points([], objectives, index, items, None, [1])
    assert counts["added"] == 2 and counts["events"] == 0
    assert [(p["map_id"], p["objective"]) for p in out] == [(1, 1), (1, 2)]
    assert (out[0]["x"], out[0]["y"]) in CAMP and (out[1]["x"], out[1]["y"]) in PAIR
    # the creature stands only on a map the quest has nothing to do with: no point
    assert place_points([], [{"kind": "npc", "id": 7}], index, {}, None, [3])[0] == []


def test_a_point_without_an_objective_on_the_objectives_spawn_takes_its_name():
    """Valuable Vantages: three unnamed points that are the spawns of three objectives."""
    index = SpawnIndex({}, {41: _spawns(1, (71.5, 30.4)), 42: _spawns(1, (74.2, 73.4))})
    points = [{"map_id": 1, "x": 71.5, "y": 30.4, "objective": None}, {"map_id": 1, "x": 74.2, "y": 73.4, "objective": None}]
    out, counts = place_points(points, [{"kind": "object", "id": 41}, {"kind": "object", "id": 42}], index, {}, None, [1])
    assert counts == {"moved": 0, "added": 0, "named": 2, "events": 0}
    assert [(p["x"], p["objective"]) for p in out] == [(71.5, 1), (74.2, 2)]


def test_a_quest_without_any_point_takes_its_one_event_place():
    index = SpawnIndex({}, {})
    trigger = {"text": "Scout the mine", "spots": _spawns(1, (40.0, 80.0))}
    extra = [{"text": "Use the cannon", "spots": _spawns(1, (60.0, 60.0))}]
    giver = {"map_id": 1, "x": 10.0, "y": 10.0}
    out, counts = place_points([], [], index, {}, giver, [1], trigger_end=trigger, extra_objectives=extra)
    assert out == [{"map_id": 1, "x": 40.0, "y": 80.0, "objective": None}] and counts["events"] == 1
    # an escort's trigger is where the walk ends: the extra objective's place instead
    out, _ = place_points([], [], index, {}, giver, [1], trigger_end=trigger, extra_objectives=extra, escort=True)
    assert out == [{"map_id": 1, "x": 60.0, "y": 60.0, "objective": None}]
    # a quest with a point keeps it and takes no event place
    have = [{"map_id": 1, "x": 5.0, "y": 5.0, "objective": None}]
    assert place_points(have, [], index, {}, giver, [1], trigger_end=trigger)[0] == have


def test_no_event_place_at_the_giver_or_turn_in_and_none_of_several():
    index = SpawnIndex({}, {})
    trigger = {"text": "Protect her", "spots": _spawns(1, (10.5, 10.5))}
    giver, turn_in = {"map_id": 1, "x": 10.0, "y": 10.0}, {"map_id": 1, "x": 90.0, "y": 90.0}
    assert place_points([], [], index, {}, giver, [1], turn_in=turn_in, trigger_end=trigger) == (
        [], {"moved": 0, "added": 0, "named": 0, "events": 0})
    far = {"text": "Arrive", "spots": _spawns(1, (89.5, 90.5))}
    assert place_points([], [], index, {}, giver, [1], turn_in=turn_in, trigger_end=far)[0] == []
    # several places that name no objective: the route could not tell which it has been to
    several = [{"text": "A", "spots": _spawns(1, (40.0, 40.0))}, {"text": "B", "spots": _spawns(1, (60.0, 60.0))}]
    assert place_points([], [], index, {}, giver, [1], extra_objectives=several)[0] == []


def test_an_event_place_prefers_the_quests_own_map():
    index = SpawnIndex({}, {})
    trigger = {"text": "Reach it", "spots": _spawns(2, (1.0, 1.0), (2.0, 2.0), (3.0, 3.0)) + _spawns(1, (40.0, 80.0))}
    out, _ = place_points([], [], index, {}, None, [1], trigger_end=trigger)
    assert out[0]["map_id"] == 1
