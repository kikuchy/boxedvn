"""Control only a BOXEDWIN_TEST_INPUT Linux host with SDL's dummy display."""
from pathlib import Path
import time



class Driver:
    """One writer. Use a fresh private directory outside the guest mounts."""

    def __init__(self, path):
        self.path = Path(path)
        self.path.mkdir(mode=0o700, exist_ok=True)

    def _send(self, command, timeout=10):
        pending = self.path / "command"
        tmp = self.path / "command.tmp"
        error = self.path / "error"
        if pending.exists() or error.exists():
            raise RuntimeError(f"Unfinished input in {self.path}")
        tmp.write_text(command + "\n", encoding="utf-8")
        tmp.replace(pending)
        end = time.monotonic() + timeout
        while pending.exists():
            if time.monotonic() > end:
                raise TimeoutError(f"SDL did not process {command!r} within {timeout}s")
            time.sleep(.002)
        if error.exists():
            reason = error.read_text()
            error.unlink()
            raise RuntimeError(f"{command}: {reason}")

    def move(self, x, y):
        self._send(f"move {x} {y}")

    def down(self, x, y):
        self._send(f"down {x} {y}")

    def up(self, x, y):
        self._send(f"up {x} {y}")

    def keydown(self, name):
        self._send(f"keydown {name}")

    def keyup(self, name):
        self._send(f"keyup {name}")

    def key(self, name):
        self.keydown(name)
        time.sleep(.04)
        self.keyup(name)

    def wheel(self, direction):
        if direction not in (-1, 1):
            raise ValueError("expected -1 or 1")
        self._send(f"wheel {direction}")

    def resize_monitor(self, width, height):
        self._send(f"resize-monitor {width} {height}")

    def close_window(self):
        self._send("close-window")

    def snap(self):
        from PIL import Image

        self._send("snap")
        with Image.open(self.path / "frame.bmp") as frame:
            return frame.convert("RGB")
