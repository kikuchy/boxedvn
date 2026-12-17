# Live software monitor geometry (Wine 11)

For an interpreter host built with `BOXEDWIN_TEST_INPUT=ON`, run
`scripts/test-wine-monitor-live.sh build/boxedwin TinyCore15Wine11.0.zip`.
The fixture keeps a maximized and a normal Win32 window alive while
switching portrait → landscape → portrait. It checks screen metrics,
the active display mode, monitor geometry, and the current work area
from `GetMonitorInfo`. If the maximized window retains the old size, it
restores and maximizes the same window, then requires a fresh
`WM_SIZE` and the new frame. The normal window must stay where it was.
A separate fixed-resolution session must reject the same live resize
request and still report its original geometry. No SAI binary is needed.

On iPad, enable **Match iPad Display** for a 32-bit Wine software session.
The picture fits immediately; after the viewport has settled for 200 ms
without a pressed guest pointer button, the Windows monitor changes too.
A window that was already maximized may keep its old size with the default
Wine configuration. If so, use its title-bar Restore and Maximize controls
without restarting the guest. Fixed-resolution, FEX64 and accelerated
sessions keep their existing behavior.

External RandR changes in stock Wine 11 notify the desktop window, not every
app. Wine's older `SPI_GETWORKAREA` API can also keep a process-local cached
value. The fixture logs both without requiring a broadcast to application
windows or confusing the legacy cache with the current monitor work area.
