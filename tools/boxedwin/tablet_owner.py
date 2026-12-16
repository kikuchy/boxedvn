"""Compare arrival against real native mouse-up with continuous WM_PAINT."""
import os
from pathlib import Path
import subprocess
import sys
import time

from sdl_driver import Driver
from tablet_owner_metrics import audit, audit_backlog


def main():
    host, wine, run = map(Path,sys.argv[1:4])
    mode = sys.argv[4] if len(sys.argv) > 4 else ""
    lifetime = mode == "lifetime"
    driver = Driver(run / "control")
    log = run / "apps" / "owner.log"
    argv=[host, "-zip", wine, "-root", run/"root", "-mount_drive", run/"apps", "d",
          "-resolution", "800x600", "-env", "WINEDLLOVERRIDES=wintab32=n;mscoree,mshtml=",
          "/bin/wine", r"D:\owner.exe"]
    env=dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_RENDER_DRIVER="software",
             SDL_AUDIODRIVER="dummy", BOXEDWIN_PEN_MOUSE="1", BOXEDWIN_TEST_DIR=str(driver.path))
    with (run/"host.log").open("w") as hostlog:
        proc = subprocess.Popen(argv, env=env, stdout=hostlog, stderr=subprocess.STDOUT)
        try:
            def witness(prefix,n=1,timeout=20):
                deadline=time.monotonic()+timeout
                while time.monotonic()<deadline:
                    if log.exists():
                        rows=[row for row in log.read_text().splitlines() if row.startswith(prefix+" ")]
                        if len(rows)>=n:
                            print(rows[n-1],flush=True)
                            return dict((k,int(v)) for k,v in (x.split("=") for x in rows[n-1].split()[1:]))
                    if proc.poll() is not None:
                        raise RuntimeError(f"early guest exit {proc.returncode} before {prefix}")
                    time.sleep(.005) # Observe guest acknowledgement, never used as input pacing.
                raise TimeoutError(prefix)

            def stroke(y,n):
                driver.move(180,y)
                driver.down(181,y)
                witness("mouse-down", n)
                for x in range(184, 257, 4):
                    driver.move(x,y)
                    witness(f"move-{x}",n)
                driver.up(259,y)

            witness("ready",timeout=90)
            if mode == "backlog":
                driver.move(150,150)
                driver.keydown("w")
                witness("pause-enter")
                driver.keyup("w")
                driver.key("F6")
                driver.move(180,170)
                driver.down(181,170)
                time.sleep(.05)
                for x in range(184,257,4):
                    driver.move(x,170)
                    time.sleep(.01)
                driver.up(259,170)
                driver.move(265,170)
                driver.key("F8")
                # Do not pace on any mouse acknowledgement during the pause:
                # the entire gesture must be pending before the UI resumes.
                witness("pause-return")
                witness("release")
                witness("idle-mouse-up")
                driver.key("Escape")
                witness("closed")
                status=proc.wait(timeout=30)
                if status != 0:
                    raise RuntimeError(f"unexpected host exit {status}")
                return audit_backlog(run)

            driver.move(150,130)
            driver.key("b")
            witness("paint-ready")
            driver.key("F6")
            stroke(170,1)
            busy=witness("busy-mouse-up")
            driver.move(750,165)
            unrelated=witness("unrelated-motion")
            assert unrelated["seq"] == busy["seq"], (busy,unrelated)
            driver.key("i")
            witness("painting-stopped")
            witness("release")
            driver.key("t")
            witness("reopened")
            stroke(250,2) # No invalidation after reopen: normal idle drawing control.
            witness("idle-mouse-up")
            witness("release", 2)
            driver.key("F8")
            if lifetime:
                driver.key("u")
                witness("retained-timer-safe")
            driver.key("Escape")
            witness("closed")
            status=proc.wait(timeout=30)
            if status != 0:
                raise RuntimeError(f"unexpected host exit {status}")
            return audit(run, lifetime)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()


if __name__=="__main__":
    sys.exit(main())
