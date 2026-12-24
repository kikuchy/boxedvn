"""Prove both live resizes reach the same Wine Win32 window."""
import os
from pathlib import Path
import subprocess
import sys
import time

from sdl_driver import Driver


def wait_for(marker, report, guest, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if report.exists() and marker in report.read_text():
            return
        if guest.poll() is not None:
            raise RuntimeError(f"guest exited {guest.returncode} waiting for {marker}")
        time.sleep(.1)
    raise TimeoutError(f"guest did not reach {marker}")


def run_case(host, archive, run, fixed=False):
    report = run / "apps/live-monitor.txt"
    driver = Driver(run / "control")
    env = dict(os.environ, BOXEDWIN_TEST_DIR=str(driver.path), SDL_VIDEODRIVER="dummy",
               SDL_AUDIODRIVER="dummy", SDL_RENDER_DRIVER="software")
    with (run / "wine.log").open("w") as log:
        command = [host, "-zip", archive, "-root", run / "root", "-resolution", "960x1372"]
        if not fixed:
            command += ["-live-wine-monitor", "-env", "BOXEDVN_LIVE_MONITOR_REFLOW_ABI_109=1"]
        command += ["-mount_drive", run / "apps", "d", "-env",
                    "WINEDLLOVERRIDES=mscoree,mshtml=", "/bin/wine", r"D:\monitor-live.exe"]
        if fixed:
            command.append("--fixed")
        guest = subprocess.Popen(command, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            wait_for("stage=0 metrics=960x1372", report, guest, 220)
            if fixed:
                try:
                    driver.resize_monitor(1372, 960)
                except RuntimeError as exc:
                    if not str(exc).startswith("resize-monitor 1372 960: Invalid command or capture error: "):
                        raise
                else:
                    raise RuntimeError("fixed-resolution session accepted a live resize")
                wait_for("fixed metrics=960x1372", report, guest, 25)
            else:
                driver.resize_monitor(1372, 960)
                wait_for("stage=1 metrics=1372x960", report, guest, 25)
                driver.resize_monitor(960, 1372)
                wait_for("stage=2 metrics=960x1372", report, guest, 25)
            if guest.wait(timeout=45) or "BOXEDWIN_GUEST_EXIT status=0" not in (run / "wine.log").read_text():
                raise RuntimeError("guest did not exit cleanly")
        finally:
            if guest.poll() is None:
                guest.kill()
                guest.wait()
    print(report.read_text(), end="")


if __name__ == "__main__":
    host, archive, run = (Path(arg).resolve() for arg in sys.argv[1:4])
    run_case(host, archive, run / "live")
    run_case(host, archive, run / "fixed", fixed=True)
