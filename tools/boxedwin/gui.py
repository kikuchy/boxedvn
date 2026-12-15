"""Run inside a private Xvfb screen. Write artifacts only to the test directory."""
import os
import pathlib
import subprocess
import sys
import time
from PIL import ImageGrab, ImageChops

host, archive, run = map(lambda s: pathlib.Path(s).resolve(), sys.argv[1:4])
strokes = int(sys.argv[4]) if len(sys.argv) > 4 else 1
if not 1 <= strokes <= 100:
    raise ValueError("expected 1 to 100 strokes")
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
    until("canvas", lambda im: im.crop((200,200,500,400)).getextrema()==((255,255),)*3, 360)
    action("search","--onlyvisible","--name","BoxedWine")
    # One distinct cell per drag. Check blue ink in each cell and the guest
    # stroke count independently, so dropped events cannot pass as a redraw.
    for i in range(strokes):
        x, y = 105+55*(i%10), 120+39*(i//10)
        action("mousemove",x,y,"sleep",.05,"mousedown",1,"sleep",.05,
               "mousemove",x+13,y+4,"sleep",.05,"mousemove",x+26,y+8,
               "sleep",.05,"mouseup",1)
    def drawn(im):
        for i in range(strokes):
            x, y = 105+55*(i%10), 120+39*(i//10)
            cell = im.crop((x,y,x+26,y+9))
            pixels = cell.get_flattened_data() if hasattr(cell, "get_flattened_data") else cell.getdata()
            if sum(b > 170 and r < 85 and g < 150 for r,g,b in pixels) < 150:
                return False
        return True
    stroke=until("stroke",drawn)
    time.sleep(.3)
    action("key","s")
    until("dialog",lambda im: sum(ImageChops.difference(stroke,im).convert("L").histogram()[12:])>2500)
    action("key","Return")
    saved=apps/"saved.txt"
    until("saved",lambda im: saved.exists() and saved.read_text().strip()==f"strokes={strokes}")
    action("key","Escape")
    status=guest.wait(timeout=90)
    if status or "Boxedwine shutdown" not in (run/"gui.log").read_text(errors="replace"):
        raise RuntimeError(f"incomplete shutdown (exit {status}), see gui.log")
    print(f"GUI PASS ({strokes} strokes and clean shutdown)")
    print((apps/"bench.txt").read_text())
finally:
    if guest.poll() is None:
        guest.kill()
        guest.wait()
