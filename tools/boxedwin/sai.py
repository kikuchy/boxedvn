"""Render pen strokes in the official 32-bit restricted SAI2 preview (see test-sai.sh).

This tests the Linux interpreter + WinTab, not a physical Pencil or iPad.
Coordinates assume a clean profile, an unmaximized 768x576 main window on
a 1024x768 desktop, and the default 512x512 canvas at 50% zoom.
"""
import json
import os
from pathlib import Path
from statistics import median
import subprocess
import sys
import time

from PIL import Image

from sdl_driver import Driver


def stroke(d, key, x, y, length, step):
    # Include hover before contact and a final motion after release. Avoid
    # flooding the guest timer with the whole stroke in one scheduler slice.
    d.key(key)
    d.move(x - 4, y)
    time.sleep(.08)
    d.move(x - 1, y)
    time.sleep(.05)
    d.down(x, y)
    time.sleep(.14)
    for offset in range(1, length, step):
        d.move(x + offset, y)
        time.sleep(.033)
    time.sleep(.08)
    d.up(x + length, y)
    time.sleep(.07)
    d.move(x + length + 1, y)
    time.sleep(.1)
    d.key("F8")
    d.move(715, 100)


# The two pairs reverse order to catch a one-off initial/tool effect.
PRESSURE = (("F6", 215), ("F7", 252), ("F7", 319), ("F6", 399))


def widths(im, xs, y, radius):
    # SAI's default Brush also varies opacity. Light ink is gray, not black.
    p = im.load()
    return [sum(max(p[x, j]) < 230 for j in range(y - radius, y + radius + 1))
            for x in xs]


def pressure_widths(im):
    return [widths(im, range(510, 640), y, 15) for _, y in PRESSURE]


def pressure_pass(rows):
    # A dot, a gap, an unchanged frame, a cursor ring, or four identical
    # mouse strokes cannot pass. Compare only the long central sections.
    if len(rows) != len(PRESSURE):
        return False
    for row, (key, _) in zip(rows, PRESSURE):
        lo, hi = (11, 19) if key == "F6" else (22, 28)
        if min(row) == 0 or not lo <= median(row) <= hi:
            return False
    return True


def cell(i):
    return 457 + i % 10 * 25, 186 + i // 10 * 25


def grid_results(im, count):
    pixels = im.load()
    for i in range(count):
        x, y = cell(i)
        row = widths(im, range(x + 3, x + 10), y, 7)
        # Require a blank border, so one continuous drag across several
        # cells cannot count as separate successful strokes.
        sides = ((a, b) for a in (x - 4, x + 19) for b in range(y - 7, y + 8))
        ends = ((a, b) for a in range(x - 4, x + 20) for b in (y - 8, y + 8))
        lo, hi = min(row), max(row)
        edge = any(max(pixels[p]) < 230 for p in sides) or any(max(pixels[p]) < 230 for p in ends)
        problems = []
        if lo == 0:
            ink = any(max(pixels[a, b]) < 230
                      for a in range(x - 3, x + 19) for b in range(y - 7, y + 8))
            problems.append("partial" if ink or edge else "blank")
        if hi > 8:
            problems.append("wide")
        if edge:
            problems.append("border")
        yield {"cell": f"r{i // 10 + 1}c{i % 10 + 1}", "x": x, "y": y,
               "widths": row, "problems": problems}


def grid_missing(im, count):
    return [i for i, row in enumerate(grid_results(im, count)) if row["problems"]]


def grid_count(im, count):
    return count - len(grid_missing(im, count))


def exercise(d, guest, run, mode):
    def until(name, check, limit=90, save=True, allow_exit=False):
        end = time.monotonic() + limit
        while time.monotonic() < end:
            if guest.poll() is not None:
                if allow_exit:
                    return None
                raise RuntimeError(f"early exit at {name}; see sai.log")
            frame = d.snap()
            if check(frame):
                if save:
                    frame.save(run / f"{name}.png")
                    print(name, flush=True)
                return frame
            time.sleep(.5)
        frame.save(run / f"failed-{name}.png")
        raise TimeoutError(name)

    def click(x, y):
        d.move(x, y)
        time.sleep(.25)
        d.down(x, y)
        time.sleep(.2)
        d.up(x, y)

    until("restricted", lambda im: im.getbbox() == (224, 334, 800, 435)
          and im.getpixel((470, 411))[2] > 175, 300)
    d.key("Return")
    until("main", lambda im: im.getbbox() == (0, 0, 768, 576)
          and im.getpixel((540, 223)) == (192, 192, 192), 240)
    time.sleep(7)
    d.keydown("Left Ctrl")
    time.sleep(.12)
    d.key("n")
    time.sleep(.12)
    d.keyup("Left Ctrl")
    until("new", lambda im: im.getpixel((140, 155)) == (48, 48, 48)
          and im.getpixel((217, 211))[0] > 240)
    d.key("Return")
    until("blank", lambda im: im.crop((451, 173, 705, 427)).getextrema() == ((255, 255),) * 3)
    click(297, 343)
    # The selected tile is blue, with a slightly different hover shade.
    until("brush", lambda im: im.getpixel((305, 328)) in ((212, 212, 255), (219, 219, 255)))

    incomplete = None
    if mode == "close-window":
        stroke(d, "F7", 485, 215, 181, 3)
        until("unsaved-stroke", lambda im: min(widths(im, range(510, 640), 215, 15)) > 0, 30)
    elif mode == "pressure":
        for i, (key, y) in enumerate(PRESSURE):
            stroke(d, key, 485, y, 181, 3)
            # The first stroke takes substantially longer to settle on a
            # cold prefix. Do not send another while the image is still blank.
            until(f"line-{i + 1}", lambda im: min(widths(im, range(510, 640), y, 15)) > 0, 20)
            time.sleep(5 if i == 0 else 2)
        frame = until("pressure", lambda im: pressure_pass(pressure_widths(im)), 20)
        print("SAI Brush width (px)", [(key, median(row))
              for (key, _), row in zip(PRESSURE, pressure_widths(frame))], flush=True)
    else:
        click(295, 510)  # Brush size 10 at 50% zoom.
        time.sleep(2)
        start = time.monotonic()
        for i in range(100):
            key = "F8" if mode == "grid-burst-mouse" else "F7" if i % 2 else "F6"
            stroke(d, key, *cell(i), 14, 2)
            if mode == "grid":
                # The gated test waits for visible ink before the next contact.
                # Unlike the burst modes, it is not a cadence test.
                time.sleep(5 if i == 0 else .35)
                until(f"grid-{i + 1:03d}", lambda im: grid_count(im, i + 1) == i + 1,
                      20, save=i == 0 or i % 10 == 9)
        print(f"SAI {mode}: emitted 100 strokes in {time.monotonic() - start:.2f}s", flush=True)
        if mode != "grid":
            try:
                frame = until("grid-burst-100", lambda im: not grid_missing(im, 100), 20)
            except TimeoutError:
                # Preserve the last scored frame, then close the app normally
                # even when its visual regression failed.
                with Image.open(run / "failed-grid-burst-100.png") as saved:
                    frame = saved.convert("RGB")
            results = list(grid_results(frame, 100))
            (run / "grid-cells.json").write_text(json.dumps(results, indent=2) + "\n")
            missing = [v for v in results if v["problems"]]
            if missing:
                cells = " ".join(f"{v['cell']}:{'/'.join(v['problems'])}" for v in missing)
                incomplete = f"SAI {mode}: {100 - len(missing)}/100 clean cells; failed: {cells}"
                print(incomplete, flush=True)

    if mode == "close-window":
        d.close_window()
    else:
        click(752, 12)
    # An unmodified canvas may close directly, but still check the exit
    # status and markers rather than assuming closing meant success.
    discard = until("discard", lambda im: im.getpixel((264, 243)) == (48, 48, 48)
                    and im.getpixel((285, 312))[2] > 175,
                    allow_exit=incomplete is not None)
    if discard is not None:
        d.key("Return")
    status = guest.wait(timeout=120)
    log = (run / "sai.log").read_text(errors="replace").splitlines()
    if status or "Boxedwine shutdown" not in log or "BOXEDWIN_GUEST_EXIT status=0" not in log:
        raise RuntimeError(f"incomplete shutdown (exit {status}); see sai.log")
    if incomplete:
        print("SAI guest and host exited cleanly after the incomplete drawing", flush=True)
        raise RuntimeError(incomplete)
    print(f"SAI {mode} PASS, clean guest and host shutdown")


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--classify-frame":
        with Image.open(sys.argv[2]) as frame:
            print(json.dumps(list(grid_results(frame.convert("RGB"), 100)), indent=2))
        return

    host, wine, run = [Path(v).resolve() for v in sys.argv[1:4]]
    d = Driver(run / "control")
    env = dict(os.environ, BOXEDWIN_TEST_DIR=str(d.path), BOXEDWIN_PEN_MOUSE="1")
    args = [host, "-root", run / "root", "-zip", wine, "-mount_drive", run / "apps", "d",
            "-env", "WINEDLLOVERRIDES=wintab32=n;mscoree,mshtml=", "-resolution", "1024x768",
            "/bin/wine", r"D:\sai2.exe"]
    with (run / "sai.log").open("w") as log:
        guest = subprocess.Popen(args, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            exercise(d, guest, run, sys.argv[4])
        finally:
            if guest.poll() is None:
                guest.kill()
                guest.wait()


if __name__ == "__main__":
    main()
