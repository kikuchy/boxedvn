"""Check exact native move coordinates, WinTab ordering and process shutdown."""
from pathlib import Path


def audit(run, lifetime):
    records = []
    for line in (run/"apps"/"owner.log").read_text().splitlines():
        name, *metrics = line.split()
        values = dict((k, int(v)) for k, v in (token.split("=") for token in metrics))
        assert values["errors"] == 0, line
        records.append((name, values))

    status = (run/"host.log").read_text(errors="replace").splitlines()
    assert "BOXEDWIN_GUEST_EXIT status=0" in status and "Boxedwine shutdown" in status
    assert not any("win32u.so+0x803" in row for row in status)

    def events(name):
        return [(i, row) for i, (event, row) in enumerate(records) if event == name]

    ((d1, down1), (d2, down2)) = events("mouse-down")
    (u1, up1), = events("busy-mouse-up")
    (u2, up2), = events("idle-mouse-up")
    (p1, _), = events("paint-ready")
    (o1, other), = events("unrelated-motion")
    (stop, stopped), = events("painting-stopped")
    (reopen, reopened), = events("reopened")
    ((r1, release1), (r2, release2)) = events("release")
    (end, closed), = events("closed")
    assert p1 < d1 < u1 < o1 < stop < reopen < d2 < u2 < end
    # The owner sees each commanded move exactly once, plus the final pointer
    # position update generated while routing ordinary native button-up.
    expected = list(range(184, 257, 4)) + [259]
    for lo, hi in ((d1, u1), (d2, u2)):
        assert [int(event[5:]) for event, _ in records[lo:hi] if event.startswith("move-")] == expected
    assert up1["down"] == up1["up"] == 1 and up1["moves"] == len(expected)
    assert up2["down"] == up2["up"] == 2 and up2["moves"] == 2*len(expected)
    assert up1["paints"] >= 10 and other["paints"] > up1["paints"]
    assert other["seq"] == stopped["seq"] == up1["seq"]
    assert reopened["seq"] == 23 and reopened["open"] == 2
    assert release1["contacts"] == 20 and release1["releases"] == 1 and release1["seq"] == 22
    assert release2["contacts"] == 40 and release2["releases"] == 2 and release2["seq"] == 45
    assert closed["contacts"] == 40 and closed["releases"] == 2 and closed["seq"] == 45
    assert closed["open"] == (3 if lifetime else 2)
    (_, first), _ = events("move-184")
    if lifetime:
        (safe, retained), = events("retained-timer-safe")
        assert safe > u2 and retained["open"] == 3 and retained["seq"] == 45
        assert 0 < first["contacts"] <= 2
        assert up1["contacts"] == 20 and up1["releases"] == 1 and r1 < u1
        print(f"PASS: x coordinates {expected} in both strokes; busy paint {up1['paints']}; "
              f"light samples first move {first['contacts']}, at up 20; two releases, safe retained timer, exit 0.")
        return 0
    assert stop < r1 < reopen
    assert down1["contacts"] == first["contacts"] == up1["contacts"] == up1["releases"] == 0
    assert not any(row["contacts"] for _, row in records[d1:u1+1])
    print(f"RED: same x coordinates {expected} in both strokes; busy paint {up1['paints']}; "
          "no light samples before native up, all 20 + release after stopping paint; exit 0.")
    return 1


def audit_backlog(run):
    records = []
    for line in (run/"apps"/"owner.log").read_text().splitlines():
        name, *fields = line.split()
        values = dict((k, int(v)) for k, v in (field.split("=") for field in fields))
        assert values["errors"] == 0, line
        records.append((name, values))
    status = (run/"host.log").read_text(errors="replace").splitlines()
    assert "BOXEDWIN_GUEST_EXIT status=0" in status and "Boxedwine shutdown" in status
    assert not any("win32u.so+0x803" in row for row in status)

    def once(name):
        (event,) = [(i, v) for i, (key, v) in enumerate(records) if name == key]
        return event

    entered, _ = once("pause-enter")
    resumed, pause = once("pause-return")
    down, at_down = once("mouse-down")
    release, at_release = once("release")
    up, at_up = once("idle-mouse-up")
    closed, end = once("closed")
    assert entered < resumed < down < up < closed
    assert pause["down"] == pause["contacts"] == 0
    # If motion was not coalesced, the host did not actually stall while
    # the gesture was being sent. Do not mistake that run for a pass.
    assert 1 <= at_up["moves"] < 20, at_up
    assert at_release["contacts"] == 20 and at_release["seq"] == 22
    assert end["down"] == end["up"] == end["releases"] == 1
    assert end["contacts"] == 20 and end["seq"] == 23
    assert at_down["releases"] == 0 and down < release, (
        "The full WinTab stroke overtook the queued mouse-down", records)
    print(f"PASS: native down precedes pen release after a UI pause; "
          f"20 pressure samples, {at_up['moves']} coalesced move(s), exit 0.")
    return 0
