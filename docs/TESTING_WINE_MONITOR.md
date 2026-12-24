# Live software monitor geometry (Wine 11)

For a Linux interpreter host built with `BOXEDWIN_TEST_INPUT=ON`, run the
fixture with a **staged, patched** Wine 11 ZIP. From the repository root:

```sh
runtime="$(mktemp -d)"
scripts/stage-local-runtime.sh "$runtime" --require-patched-wine
scripts/test-wine-monitor-live.sh build/boxedwin "$runtime/boxedwine.zip"
```

The pinned download (unmodified `TinyCore15Wine11.0.zip`, cached at
`third_party/rootfs/wine11.zip`) is a negative control: the monitor changes
size, but an already maximized window does not fill the new work area.
The fixture keeps a maximized and a normal Win32 window alive while
switching portrait → landscape → portrait. It checks screen metrics,
the active display mode, monitor geometry, and the current work area
from `GetMonitorInfo`. It requires a fresh maximized `WM_SIZE` and the
new frame without restoring the window. Its stored restore bounds and
the separate normal window must stay unchanged.
A separate fixed-resolution session must reject the same live resize
request and still report its original geometry. No SAI binary is needed.

On iPad, enable **Match iPad Display** for a 32-bit Wine software session.
The picture fits immediately; after the viewport has settled for 200 ms
without a pressed guest pointer button, the Windows monitor changes too.
The Wine 11 reflow patch moves only already maximized top-level windows
to the new work area, on their own UI threads. For a local iPad or Simulator
build that must include this and the SAI edit-history fix, pass
`--bundle-local-runtime --require-patched-wine`. These flags use both patched
i386 Unix modules:

- `build/wine11-sai-history/ntdll.so` or `BOXEDVN_WINE11_LOCAL_NTDLL`, built with
  [the in-place rename patch](../tools/buildWine/patches/wine11-in-place-file-rename.patch).
- `build/wine11-live-monitor/win32u.so` or `BOXEDVN_WINE11_LOCAL_WIN32U`, built with
  [the reflow patch](../tools/buildWine/patches/wine11-reflow-maximized-on-display-change.patch).

The strict flag stops staging if an input is missing or is the pinned stock
module. It takes already-built modules; it does not compile Wine or replace
the runtime in an existing app. With only `--bundle-local-runtime`, staging
still accepts the pinned stock archive if there are no local modules.
Stock Wine may need one
manual Restore/Maximize after rotation. Fixed-resolution, FEX64 and
accelerated sessions keep their existing behavior.

When rebuilding only `win32u.so` for the pinned v64 archive, use the
[upstream Boxedwine v64 manifest](https://github.com/danoon2/Boxedwine/blob/c9b338ba43cf0c14329dfbda154d29c9c0eed16f/tools/buildWine/filesystem_wine11.json)
and its matching Wine patch series before applying the reflow patch.
The clean Wine 11.0 tag uses GDI driver ABI 108; the pinned v64 X11 module
requires ABI 109. The local staging script rejects a reflow module built
for the wrong ABI rather than replacing the working one.

External RandR changes in stock Wine 11 notify the desktop window, not every
app. Wine's older `SPI_GETWORKAREA` API can also keep a process-local cached
value. The fixture logs both without requiring a broadcast to application
windows or confusing the legacy cache with the current monitor work area.
