"""Exercise the Win32 fixture, not SAI, using the host's SDL event handler."""
import os
from pathlib import Path
import subprocess
import sys
import time

from PIL import ImageChops

from sdl_driver import Driver


def cell(i):
    return 105 + 55 * (i % 10), 120 + 39 * (i // 10)


def widths(frame, n):
    """Blue ink on three cross-sections of each horizontal stroke."""
    pixels = frame.load()
    result = []
    for i in range(n):
        x, y = cell(i)
        counts = []
        for dx in (8, 13, 18):
            count = 0
            for dy in range(-13, 14):
                r, g, b = pixels[x + dx, y + dy]
                if b > 170 and r < 85 and g < 150:
                    count += 1
            counts.append(count)
        result.append(counts)
    return result


def drag(driver, i):
    x, y = cell(i)
    driver.move(x, y)
    time.sleep(.04)
    driver.down(x, y)
    time.sleep(.04)
    driver.move(x + 13, y)
    time.sleep(.04)
    driver.move(x + 26, y)
    time.sleep(.04)
    driver.up(x + 26, y)


def exercise(driver, guest, run, strokes):
    start = time.monotonic()
    saved = run / "apps" / "saved.txt"
    if saved.exists():
        raise RuntimeError("Use a fresh run directory without saved.txt")

    def until(name, check, limit=45):
        deadline = time.monotonic() + limit
        while time.monotonic() < deadline:
            if guest.poll() is not None:
                raise RuntimeError(f"early exit during {name}, see gui.log")
            frame = driver.snap()
            if check(frame):
                frame.save(run / f"{name}.png")
                print(name, round(time.monotonic() - start, 3), flush=True)
                return frame
            time.sleep(.25)
        frame.save(run / f"failed-{name}.png")
        raise TimeoutError(name)

    def blank(frame):
        return frame.crop((90, 105, 660, 490)).getextrema() == ((255, 255),) * 3

    until("canvas", blank, 360)
    for i in range(strokes):
        drag(driver, i)
    until("mouse", lambda im: all(min(w) >= 16 for w in widths(im, strokes)))

    # The guest clears the canvas and stops painting from mouse messages. A
    # missing WinTab DLL, packet or pen-up cannot pass on the mouse path.
    driver.key("t")
    until("tablet", blank)
    pen_count = max(strokes, 2)
    for i in range(pen_count):
        driver.key("F7" if i % 2 else "F6")
        drag(driver, i)
    driver.key("F8")

    def pressure_drawn(im):
        for i, w in enumerate(widths(im, pen_count)):
            # Nominal 4px and 18px from 768 and 4095 units of pressure.
            lo, hi = (16, 20) if i % 2 else (3, 5)
            if min(w) < lo or max(w) > hi:
                return False
        return True

    ink = until("pressure", pressure_drawn)
    samples = widths(ink, pen_count)
    print(f"WinTab widths (px): light={sorted({v for w in samples[::2] for v in w})} "
          f"firm={sorted({v for w in samples[1::2] for v in w})}", flush=True)
    driver.key("s")
    until("dialog", lambda im: sum(ImageChops.difference(
        ink, im).crop((280, 250, 520, 348)).convert("L").histogram()[12:]) > 2500)
    driver.key("Return")
    expected = f"mouse={strokes} pen={pen_count}"
    until("saved", lambda im: saved.exists() and saved.read_text().strip() == expected)
    driver.key("Escape")
    status = guest.wait(timeout=90)
    log = (run / "gui.log").read_text(errors="replace").splitlines()
    if status or "Boxedwine shutdown" not in log or "BOXEDWIN_GUEST_EXIT status=0" not in log:
        raise RuntimeError(f"incomplete shutdown (exit {status}), see gui.log")
    print(f"GUI PASS ({expected}, dialog, clean guest and host shutdown)")
    print((run / "apps" / "bench.txt").read_text())


def main():
    host, archive, run = map(lambda s: Path(s).resolve(), sys.argv[1:4])
    strokes = int(sys.argv[4]) if len(sys.argv) > 4 else 100
    if not 1 <= strokes <= 100:
        raise ValueError("expected 1 to 100 strokes")
    driver = Driver(run / "control")
    # Reuse the probe's initialized Wine prefix. Remaining in the same run
    # directory also avoids invoking wineboot and first-use dialogs twice.
    root = run / "root"
    root.mkdir(exist_ok=True)
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_RENDER_DRIVER="software",
               SDL_AUDIODRIVER="dummy", BOXEDWIN_PEN_MOUSE="1",
               BOXEDWIN_TEST_DIR=str(driver.path))
    args = [host, "-zip", archive, "-root", root, "-mount_drive", run / "apps", "d",
            "-resolution", "800x600", "-env", "WINEDLLOVERRIDES=wintab32=n;mscoree,mshtml=",
            "/bin/wine", r"D:\draw.exe"]
    with (run / "gui.log").open("w") as log:
        guest = subprocess.Popen(args, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            exercise(driver, guest, run, strokes)
        finally:
            if guest.poll() is None:
                guest.kill()
                guest.wait()


if __name__ == "__main__":
    main()
