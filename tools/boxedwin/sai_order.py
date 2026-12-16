"""Join SAI grid cell evidence to a development WinTab/mouse trace.

This only analyzes a saved trace. It does not inject, delay, or reorder
input. Mouse events are messages removed from the guest's queue, not proof
that the guest's window procedure acted on them.
"""
import csv
import json
import sys

DOWN = 0x0201
DOUBLE_CLICK = 0x0203
UP = 0x0202


def trace_events(stream):
    events = []
    for seq, row in enumerate(csv.DictReader(stream)):
        event = {key: value if key == "tag" else int(value) for key, value in row.items()}
        event["seq"] = seq
        events.append(event)
    return events


def _tablet_edges(events, tag):
    edges = {}
    pressed = False
    for event in events:
        if event["tag"] != tag:
            continue
        contact = bool(event["d"])
        if contact != pressed:
            xy = (round(event["b"] * 1023 / 65535), round(event["c"] * 767 / 65535))
            edges.setdefault((contact, xy), []).append(event)
        pressed = contact
    return edges


def _single(events):
    # Do not silently choose between ambiguous duplicate observations.
    return events[0] if len(events) == 1 else None


def _mouse_edge(events, messages, xy):
    return _single([e for e in events if e["tag"] == "m" and e["a"] in messages
                    and xy in ((e["b"], e["c"]), (e["e"], e["f"]))])


def _ms_delta(later, earlier):
    if later is None or earlier is None:
        return None
    # GetTickCount is a 32-bit counter; handle wrap close to this stroke.
    return ((later["when"] - earlier["when"] + (1 << 31)) % (1 << 32)) - (1 << 31)


def correlate(cells, events):
    submitted = _tablet_edges(events, "p")
    read = _tablet_edges(events, "g")
    for cell in cells:
        start = (cell["x"], cell["y"])
        stop = (cell["x"] + 14, cell["y"])
        clicks = (_mouse_edge(events, (DOWN, DOUBLE_CLICK), start),
                  _mouse_edge(events, (UP,), stop))
        sent = (_single(submitted.get((True, start), [])),
                _single(submitted.get((False, stop), [])))
        accepted = (_single(read.get((True, start), [])),
                    _single(read.get((False, stop), [])))
        yield {
            "cell": cell["cell"],
            "image_problems": cell["problems"],
            "tablet_serials": [e["a"] if e else None for e in sent],
            "read_serials": [e["a"] if e else None for e in accepted],
            "mouse_messages": [e["a"] if e else None for e in clicks],
            "read_minus_mouse_ms": [_ms_delta(pen, mouse) for pen, mouse in zip(accepted, clicks)],
            "pen_down_read_after_mouse_up": (accepted[0]["seq"] > clicks[1]["seq"]
                                               if accepted[0] and clicks[1] else None),
        }


def trace_totals(events):
    return {
        tag: len({e["a"] for e in events if e["tag"] == tag})
        for tag in ("p", "t", "g")
    }


def main():
    with open(sys.argv[1]) as cells, open(sys.argv[2], newline="") as trace:
        events = trace_events(trace)
        print(json.dumps({"unique_serials": trace_totals(events),
                          "cells": list(correlate(json.load(cells), events))}, indent=2))


if __name__ == "__main__":
    main()
