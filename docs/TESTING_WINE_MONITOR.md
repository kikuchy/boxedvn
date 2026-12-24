# Live software monitor geometry (Wine 11)

For an interpreter host built with `BOXEDWIN_TEST_INPUT=ON`, run
`scripts/test-wine-monitor-live.sh build/boxedwin TinyCore15Wine11.0.zip`.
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
to the new work area, on their own UI threads. The regression needs a
Wine 11 archive with that patch. A local build can overlay its i386 Unix
`win32u.so` using `BOXEDVN_WINE11_LOCAL_WIN32U`. Stock Wine may need one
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
