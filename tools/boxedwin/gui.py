"""Run inside a private Xvfb screen. Write artifacts only to the test directory."""
import os
import pathlib
import subprocess
import sys
import time
from PIL import ImageGrab, ImageChops

host, archive, run = map(lambda s: pathlib.Path(s).resolve(), sys.argv[1:])
apps = run / "apps"
root = run / "gui-root"
root.mkdir()
start = time.monotonic()
env = dict(os.environ, SDL_VIDEODRIVER="x11", SDL_RENDER_DRIVER="software", SDL_AUDIODRIVER="dummy")
guest = subprocess.Popen([host, "-zip", archive, "-root", root, "-mount_drive",
                          apps, "d", "-resolution", "800x600", "/bin/wine", r"D:\draw.exe"],
                         env=env, stdout=open(run/"gui.log","w"), stderr=subprocess.STDOUT)

def action(*args):
    subprocess.run(["xdotool", *map(str,args)], check=True, timeout=10)

def snap(name):
    frame = ImageGrab.grab(xdisplay=os.environ["DISPLAY"]).convert("RGB")
    frame.save(run/f"{name}.png")
    return frame

def until(name, check, limit=40):
    deadline = time.monotonic()+limit
    while time.monotonic()<deadline:
        if guest.poll() is not None:
            raise RuntimeError(f"early exit during {name}, see gui.log")
        frame = snap(name)
        if check(frame):
            print(name, round(time.monotonic()-start, 3), flush=True)
            return frame
        time.sleep(.3)
    raise TimeoutError(name)

try:
    before = until("canvas", lambda im: im.crop((200,200,500,400)).getextrema()==((255,255),)*3, 150)
    action("search","--onlyvisible","--name","BoxedWine")
    action("mousemove",230,240,"mousedown",1)
    for i in range(12):
        action("mousemove",230+20*i,240+10*i)
        time.sleep(.06)
    action("mouseup",1)
    def drawn(im):
        diff=ImageChops.difference(before,im).crop((200,200,500,400))
        return sum(diff.getchannel("R").histogram()[150:])>1800
    stroke=until("stroke",drawn)
    action("key","s")
    until("dialog",lambda im: sum(ImageChops.difference(stroke,im).convert("L").histogram()[12:])>2500)
    action("key","Return")
    saved=apps/"saved.txt"
    until("saved",lambda im: saved.exists() and saved.read_text().strip()=="strokes=1")
    action("key","Escape")
    assert guest.wait(timeout=45)==0
    assert "Boxedwine shutdown" in (run/"gui.log").read_text(errors="replace")
    print((apps/"bench.txt").read_text())
finally:
    if guest.poll() is None:
        guest.kill()
        guest.wait()
