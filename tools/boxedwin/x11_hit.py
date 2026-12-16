"""Exercise the real BoxedWine Linux SDL→X11 path without Wine."""
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import time

from sdl_driver import Driver


def wait_for(guest, logfile, marker):
    end = time.monotonic() + 10
    while marker not in logfile.read_text(errors="replace"):
        if guest.poll() is not None:
            raise RuntimeError(f"guest exit {guest.returncode} before {marker}; see {logfile}")
        if time.monotonic() >= end:
            raise TimeoutError(f"waiting for {marker}; see {logfile}")
        time.sleep(.01)


def main():
    host = Path(sys.argv[1]).resolve()
    run = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else Path(tempfile.mkdtemp())
    repo = Path(__file__).resolve().parents[2]
    root = run / "root"
    root.mkdir(parents=True)
    cc = shlex.split(os.environ.get("CC", "cc"))
    subprocess.run([*cc, "-m32", "-nostdlib", "-static", "-fno-pie", "-no-pie",
                    "-fno-stack-protector", "-O2", "-I", repo / "tools/x11",
                    "-o", root / "x11-hit", repo / "tools/boxedwin/x11-hit.c"],
                   check=True)
    log = run / "x11-hit.log"
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy",
               SDL_RENDER_DRIVER="software", BOXEDWIN_TEST_DIR=str(run / "control"))
    env.pop("BOXEDWIN_PEN_MOUSE", None)
    d = Driver(run / "control")
    with log.open("w") as out:
        guest = subprocess.Popen([host, "-root", root, "-nozip", "-resolution",
                                  "1024x768", "/x11-hit"], env=env, stdout=out,
                                 stderr=subprocess.STDOUT)
        try:
            wait_for(guest, log, "X11_HIT_READY")
            for i, (x, y) in enumerate(((450, 250), (90, 165), (145, 110),
                                        (180, 110), (270, 270), (230, 230),
                                        (450, 250), (450, 250))):
                d.move(x, y)
                d.down(x, y)
                d.up(x, y)
                wait_for(guest, log, f"X11_HIT_CASE_DONE={i:08x}")
            status = guest.wait(timeout=20)
            lines = log.read_text(errors="replace").splitlines()
            if status or "X11_HIT_PASS" not in lines or "BOXEDWIN_GUEST_EXIT status=0" not in lines:
                raise RuntimeError(f"X11 hit-test guest failed ({status}); see {log}")
        finally:
            if guest.poll() is None:
                guest.kill()
                guest.wait()
    print(f"X11 transient, clipping, stacking and grab PASS: {log}")


if __name__ == "__main__":
    main()
