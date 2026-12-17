/*
 * BoxedVN: verify Wine's monitor/work area, not just the emulator X root.
 * Copyright (C) 2026 The BoxedWine Team. GPLv2 or later; see license.txt.
 */
#include <windows.h>
#include <stdio.h>

int main(void) {
    FILE *out = fopen("D:\\monitor-size.txt", "w");
    if (!out) return 1;
    RECT work = {0};
    POINT origin = {0, 0};
    MONITORINFO monitor = {.cbSize = sizeof(monitor)};
    if (!SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0) ||
        !GetMonitorInfoW(MonitorFromPoint(origin, MONITOR_DEFAULTTOPRIMARY), &monitor)) {
        fclose(out);
        return 2;
    }
    fprintf(out, "%dx%d monitor=%ldx%ld work=%ldx%ld\n",
            GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN),
            monitor.rcMonitor.right - monitor.rcMonitor.left,
            monitor.rcMonitor.bottom - monitor.rcMonitor.top,
            work.right - work.left, work.bottom - work.top);
    return fclose(out) == 0 ? 0 : 3;
}
