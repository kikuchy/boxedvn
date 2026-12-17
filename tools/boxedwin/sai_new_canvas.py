"""Exercise JP SAI2's actual File/New, confirmation, repaint and modal focus."""
import os
from pathlib import Path
import re
import subprocess
import sys
import time

from PIL import ImageChops

from sdl_driver import Driver


def exercise(d, guest, run):
    def until(name, predicate, limit=55):
        start = time.monotonic()
        while True:
            if guest.poll() is not None:
                raise RuntimeError(f"early guest exit at {name}; see sai.log")
            frame = d.snap()
            if predicate(frame):
                frame.save(run / f"{name}.png")
                print(f"{name} ({time.monotonic() - start:.2f}s)", flush=True)
                return frame
            if time.monotonic() - start > limit:
                frame.save(run / f"failed-{name}.png")
                raise TimeoutError(name)
            time.sleep(.3)

    def click(x, y):
        d.move(x, y)
        time.sleep(.19)
        d.down(x, y)
        time.sleep(.13)
        d.up(x, y)

    def new_dialog(image):
        return (image.getpixel((166, 158)) == (48, 48, 48)
                and image.getpixel((270, 224)) == (255, 255, 255))

    def painted(image):
        p = image.load()
        return all(any(max(p[x, y]) < 230 for y in range(230, 270))
                   for x in range(508, 605))

    until("restricted", lambda i: i.getbbox() == (322, 334, 702, 435)
          and i.getpixel((467, 406))[2] > 200, 230)
    d.key("Return")
    until("main", lambda i: i.getbbox() == (0, 0, 768, 576)
          and i.getpixel((540, 223)) == (192, 192, 192), 100)

    # Use pointer input on both controls, not Ctrl+N/Return. A keyboard-only
    # success would not cover the reported popup click / confirmation path.
    click(21, 35)
    until("file-menu", lambda i: i.getpixel((10, 34)) == (212, 236, 255)
          and i.getpixel((270, 224)) == (248, 248, 248))
    click(73, 62)
    until("new-canvas-dialog", new_dialog)
    click(467, 410)
    until("canvas-created", lambda i: i.crop((444, 174, 695, 425)).getextrema()
          == ((255, 255),) * 3)

    click(297, 343)
    d.move(475, 250)
    time.sleep(.15)
    d.down(475, 250)
    for x in range(480, 638, 7):
        d.move(x, 250)
        time.sleep(.035)
    d.up(638, 250)
    d.move(711, 120)
    paint = until("canvas-responds-to-input", painted)

    d.keydown("Left Ctrl")
    try:
        d.key("n")
    finally:
        d.keyup("Left Ctrl")
    until("second-dialog", new_dialog)
    d.key("Escape")
    until("returned-to-first-canvas", painted)

    click(754, 12)
    until("discard", lambda i: i.getpixel((750, 10)) == (192, 192, 192)
          and sum(ImageChops.difference(paint, i).crop((150, 210, 610, 390))
                  .convert("L").histogram()[25:]) > 3500)
    d.key("Return")


def main():
    host, wine, run = (Path(v).resolve() for v in sys.argv[1:4])
    mode = sys.argv[4]
    if mode not in ("native", "builtin"):
        raise ValueError("expected native or builtin")
    override = "n" if mode == "native" else "b"
    d = Driver(run / "control")
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy",
               SDL_RENDER_DRIVER="software", BOXEDWIN_TEST_DIR=str(d.path))
    env.pop("BOXEDWIN_PEN_MOUSE", None)
    args = [host, "-root", run / "root", "-zip", wine, "-mount_drive", run / "apps", "d",
            "-resolution", "1024x768", "-env", f"WINEDLLOVERRIDES=wintab32={override};mscoree,mshtml=",
            "-env", "WINEDEBUG=+loaddll", "/bin/wine", r"D:\sai2.exe"]
    with (run / "sai.log").open("w") as log:
        guest = subprocess.Popen(args, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            exercise(d, guest, run)
            status = guest.wait(timeout=70)
        finally:
            if guest.poll() is None:
                guest.kill()
                guest.wait()
    entries = (run / "sai.log").read_text(errors="replace").splitlines()
    if status or "Boxedwine shutdown" not in entries or "BOXEDWIN_GUEST_EXIT status=0" not in entries:
        raise RuntimeError(f"guest or host failed to exit normally (status {status})")
    driver = [line for line in entries if re.search(
        r'trace:loaddll:build_module Loaded .*[\\/]wintab32\.dll" at [0-9a-f]+: (native|builtin)\s*$',
        line, re.IGNORECASE)]
    if not driver or any(not line.rstrip().endswith(f": {mode}") for line in driver):
        raise RuntimeError(f"could not verify {mode} WinTab selection from Wine's trace")
    print(driver[-1], flush=True)
    print("JP SAI2 New Canvas PASS with visible post-creation drawing and clean guest + host shutdown")


if __name__ == "__main__":
    main()
