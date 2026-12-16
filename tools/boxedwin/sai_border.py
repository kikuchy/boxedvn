"""Inspect the topology of border failures in the SAI fixture grid.

This does not change the grid's visual gate. A single faint border pixel
still fails it; connections are diagnostic rather than an acceptance rule.
"""
import json
import sys

from PIL import Image

from sai import cell, grid_results


def _components(im, x0, y0, x1, y1):
    pixels = im.load()
    unseen = {(x, y) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)
              if max(pixels[x, y]) < 230}
    labels = {}
    component = 0
    while unseen:
        component += 1
        pending = [unseen.pop()]
        while pending:
            x, y = pending.pop()
            labels[x, y] = component
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    neighbour = x + dx, y + dy
                    if neighbour in unseen:
                        unseen.remove(neighbour)
                        pending.append(neighbour)
    return labels


def _border_edges(x, y):
    yield "left", [(x - 4, b) for b in range(y - 7, y + 8)]
    yield "right", [(x + 19, b) for b in range(y - 7, y + 8)]
    yield "top", [(a, y - 8) for a in range(x - 4, x + 20)]
    yield "bottom", [(a, y + 8) for a in range(x - 4, x + 20)]


def analyze_borders(im, count=100):
    if not 1 <= count <= 100:
        raise ValueError("expected 1–100 cells of the 10×10 SAI grid")
    cells = list(grid_results(im, count))
    x0, y0 = cell(0)
    labels = _components(im, x0 - 4, y0 - 8,
                         max(c["x"] for c in cells) + 19, cells[-1]["y"] + 8)

    # Mark which visible stroke interiors a component reaches. The gaps
    # between the cells are part of the connected-component search.
    interiors = {}
    for c in cells:
        x, y = c["x"], c["y"]
        for label in {labels.get((a, b)) for a in range(x + 3, x + 10)
                      for b in range(y - 7, y + 8)} - {None}:
            interiors.setdefault(label, []).append(c["cell"])

    pixels = im.load()
    failures = []
    for c in cells:
        if "border" not in c["problems"]:
            continue
        sides = {}
        for side, ps in _border_edges(c["x"], c["y"]):
            ink = [{"x": x, "y": y, "max_rgb": max(pixels[x, y]), "reaches": interiors.get(labels[x, y], [])}
                   for x, y in ps if (x, y) in labels]
            if ink:
                sides[side] = ink
        failures.append({"cell": c["cell"], "sides": sides})
    return {"count": len(cells),
            "strict_pass": sum(not c["problems"] for c in cells),
            "central_coverage": sum(min(c["widths"]) > 0 for c in cells),
            "bridges": sorted(set(tuple(v) for v in interiors.values() if len(v) > 1)),
            "border_failures": failures}


def main():
    with Image.open(sys.argv[1]) as im:
        print(json.dumps(analyze_borders(im.convert("RGB")), indent=2))


if __name__ == "__main__":
    main()
