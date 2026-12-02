"""Tests for render.py's layout and painting, and for the id contract between
the drawings and the ha-floorplan rules that target them.

The contract tests read the built drawings from FLOORPLAN_FILES and the
cards' rules from FLOORPLAN_CARDS ({card: {"rules", "drawings"}}), which
the Nix check (default.nix `tests`) sets; without them they are skipped.
"""

import json
import os
import re
from pathlib import Path

import pytest
import render
from shapely.geometry import box


def test_stack_keeps_order_and_spacing():
    assert render.stack([0, 0, 0], [10, 10, 10], 0, 100, 5) == [0, 15, 30]


def test_stack_pulls_back_inside_its_end():
    assert render.stack([95], [10], 0, 100, 5) == [90]


def test_crop_keeps_aspect_and_contains_area():
    area = box(0, 0, 300, 100)
    x, y, w, h = render.crop(area, 1.5)
    assert w / h == pytest.approx(1.5)
    assert x <= 0 and y <= 0 and x + w >= 300 and y + h >= 100


def wall(a, b, name):
    return render.Item(name, segment=(a, b))


def test_paint_order_paints_the_nearer_wall_last():
    # Parallel faces: the one further along x + y is nearer the viewer.
    far = wall((0, 0), (100, 0), "far")
    near = wall((10, 10), (110, 10), "near")
    assert [i.svg for i in render.paint_order([near, far])] == ["far", "near"]


def test_paint_order_breaks_a_cycle_without_dropping_faces(monkeypatch):
    items = [wall((i * 10, 0), (i * 10 + 50, 0), str(i)) for i in range(3)]
    # Each must come after the next, round in a loop.
    cycle = {(0, 1): 1, (1, 2): 1, (0, 2): -1}
    index = {id(item): k for k, item in enumerate(items)}

    def in_front(a, b):
        i, j = index[id(a)], index[id(b)]
        return cycle.get((i, j), -cycle.get((j, i), 0))

    monkeypatch.setattr(render, "in_front", in_front)
    assert sorted(i.svg for i in render.paint_order(items)) == ["0", "1", "2"]


def square_room(room_id):
    return {"id": room_id, "polygon": [(0, 0), (400, 0), (400, 400), (0, 400)]}


def test_offline_spots_spread_a_rooms_devices_apart():
    watched = [{"entity": "a", "room": "hall"}, {"entity": "b", "room": "hall"}]
    spots = render.offline_spots(
        watched, [square_room("hall")], [], lambda p: p, lambda x, y, z=0: (x, y), 20
    )
    (ax, ay), (bx, by) = spots["a"], spots["b"]
    assert bx - ax == pytest.approx(20) and ay == by


def test_offline_spots_reject_an_unknown_room():
    with pytest.raises(SystemExit, match="unknown rooms: attic"):
        render.offline_spots(
            [{"entity": "a", "room": "attic"}],
            [square_room("hall")],
            [],
            lambda p: p,
            lambda x, y, z=0: (x, y),
            20,
        )


def rule_targets(rules):
    """Every element id a card's rules bind to or change."""
    out = set()
    for rule in rules:
        if "element" in rule:
            out.add(rule["element"])
        actions = rule.get("state_action") or []
        for action in actions if isinstance(actions, list) else [actions]:
            data = action.get("service_data", {})
            out.update(data.get("elements", []))
            if "element" in data:
                out.add(data["element"])
    return out


CARDS = os.environ.get("FLOORPLAN_CARDS")
FILES = os.environ.get("FLOORPLAN_FILES")
cards = json.loads(Path(CARDS).read_text()) if CARDS else {}


@pytest.mark.skipif(not (CARDS and FILES), reason="needs the built floorplan")
@pytest.mark.parametrize(
    "card,drawing",
    [(name, d) for name, card in sorted(cards.items()) for d in card["drawings"]],
)
def test_every_rule_target_is_drawn(card, drawing):
    ids = set(re.findall(r'id="([^"]+)"', (Path(FILES) / drawing).read_text()))
    assert rule_targets(cards[card]["rules"]) - ids == set()
