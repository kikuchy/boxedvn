/* Live monitor regression with one maximized and one normal Win32 window. GPLv2+ */
#include <windows.h>
#include <stdio.h>

static FILE *out;
static BOOL fixed_control;
static ULONGLONG fixed_verify_at;
static HWND maximized, normal;
static RECT original_normal;
static unsigned stage, size_events, last_size_events, restored_stage;
static int display_width, display_height;
static const int expected[][2] = {{960,1372}, {1372,960}, {960,1372}};

static BOOL rect_matches(const RECT *rect, int w, int h)
{
    return rect->left == 0 && rect->top == 0 && rect->right == w && rect->bottom == h;
}

static BOOL near_cover(const RECT *rect, int w, int h)
{
    // Native invisible resize borders may extend four pixels on each side.
    return rect->left >= -16 && rect->left <= 16 && rect->top >= -16 && rect->top <= 16 &&
           rect->right >= w - 16 && rect->right <= w + 16 &&
           rect->bottom >= h - 16 && rect->bottom <= h + 16;
}

static BOOL report_matching_monitor(void)
{
    if (stage >= sizeof(expected) / sizeof(expected[0])) return FALSE;
    const int w = expected[stage][0], h = expected[stage][1];
    MONITORINFO monitor = {.cbSize = sizeof(monitor)};
    DEVMODEW mode = {.dmSize = sizeof(mode)};
    const POINT origin = {0,0};
    RECT spi = {0}, frame, normal_frame;
    if (!GetMonitorInfoW(MonitorFromPoint(origin, MONITOR_DEFAULTTOPRIMARY), &monitor) ||
        !SystemParametersInfoW(SPI_GETWORKAREA, 0, &spi, 0) ||
        !EnumDisplaySettingsW(NULL, ENUM_CURRENT_SETTINGS, &mode) ||
        !GetWindowRect(maximized, &frame) || !GetWindowRect(normal, &normal_frame))
        return FALSE;
    const int metrics_w = GetSystemMetrics(SM_CXSCREEN), metrics_h = GetSystemMetrics(SM_CYSCREEN);
    static unsigned samples;
    if (!(samples++ % 20)) {
        fprintf(out, "observe metrics=%dx%d monitor=%ldx%ld work=%ldx%ld spi=%ldx%ld frame=%ldx%ld WM_SIZE=%u\n",
                metrics_w, metrics_h, monitor.rcMonitor.right, monitor.rcMonitor.bottom,
                monitor.rcWork.right, monitor.rcWork.bottom, spi.right, spi.bottom,
                frame.right - frame.left, frame.bottom - frame.top, size_events);
        fflush(out);
    }
    // Exercise the title-bar Restore then Maximize actions, once after Wine
    // has really received the new live display and work area.
    if (stage && metrics_w == w && metrics_h == h && rect_matches(&monitor.rcWork, w, h) &&
        !near_cover(&frame, w, h) && restored_stage != stage) {
        restored_stage = stage;
        fprintf(out, "stage=%u old maximized frame retained; restore and maximize again\n", stage);
        fflush(out);
        ShowWindow(maximized, SW_RESTORE);
        ShowWindow(maximized, SW_MAXIMIZE);
        return FALSE;
    }
    // Wine reports external RandR changes to the desktop HWND. Its legacy
    // SPI_GETWORKAREA also caches per process; validate the live rcWork, not
    // the stale cache. Require a fresh genuine WM_SIZE on the maximized app.
    if (metrics_w != w || metrics_h != h || mode.dmPelsWidth != (DWORD)w || mode.dmPelsHeight != (DWORD)h ||
        !rect_matches(&monitor.rcMonitor, w, h) ||
        !rect_matches(&monitor.rcWork, w, h) || !near_cover(&frame, w, h) ||
        !EqualRect(&normal_frame, &original_normal) || !IsZoomed(maximized) ||
        (stage && size_events <= last_size_events))
        return FALSE;

    if (fixed_control && fixed_verify_at) {
        if (GetTickCount64() < fixed_verify_at) return FALSE;
        fprintf(out, "fixed metrics=%dx%d mode=%lux%lu normal=unchanged\n",
                w, h, mode.dmPelsWidth, mode.dmPelsHeight);
        fflush(out);
        return TRUE;
    }
    if (fixed_control) fixed_verify_at = GetTickCount64() + 3000;
    last_size_events = size_events;
    fprintf(out, "stage=%u metrics=%dx%d mode=%lux%lu monitor=%ldx%ld work=%ldx%ld spi=%ldx%ld "
                 "displaychange=%dx%d WM_SIZE=%u frame=%ldx%ld normal=unchanged\n",
            stage, w, h, mode.dmPelsWidth, mode.dmPelsHeight, monitor.rcMonitor.right, monitor.rcMonitor.bottom,
            monitor.rcWork.right, monitor.rcWork.bottom, spi.right, spi.bottom,
            display_width, display_height, size_events,
            frame.right - frame.left, frame.bottom - frame.top);
    fflush(out);
    return TRUE;
}

static LRESULT CALLBACK on_message(HWND window, UINT message, WPARAM wp, LPARAM lp)
{
    if (message == WM_DISPLAYCHANGE && window == maximized) {
        display_width = LOWORD(lp);
        display_height = HIWORD(lp);
        fprintf(out, "WM_DISPLAYCHANGE %dx%d\n", display_width, display_height);
        fflush(out);
    }
    if (message == WM_SIZE && window == maximized && wp == SIZE_MAXIMIZED) ++size_events;
    if (message == WM_TIMER && window == maximized && report_matching_monitor()) {
        if (fixed_control ? GetTickCount64() >= fixed_verify_at
                          : ++stage == sizeof(expected) / sizeof(expected[0])) {
            KillTimer(window, 1);
            PostQuitMessage(0);
        }
    }
    if (message == WM_DESTROY && window == maximized) PostQuitMessage(3);
    return DefWindowProcW(window, message, wp, lp);
}

int main(int argc, char **argv)
{
    fixed_control = argc == 2 && !lstrcmpA(argv[1], "--fixed");
    out = fopen("D:\\live-monitor.txt", "w");
    if (!out) return 1;
    const HINSTANCE module = GetModuleHandleW(NULL);
    WNDCLASSW cls = {.lpfnWndProc = on_message, .hInstance = module, .lpszClassName = L"BoxedVNMonitorProbe"};
    if (!RegisterClassW(&cls)) return 2;
    normal = CreateWindowW(cls.lpszClassName, L"Normal monitor probe", WS_OVERLAPPEDWINDOW,
                           100, 120, 300, 180, NULL, NULL, module, NULL);
    maximized = CreateWindowW(cls.lpszClassName, L"Maximized monitor probe", WS_OVERLAPPEDWINDOW,
                              110, 130, 320, 160, NULL, NULL, module, NULL);
    if (!maximized || !normal || !SetTimer(maximized, 1, 50, NULL)) return 3;
    ShowWindow(normal, SW_SHOWNOACTIVATE);
    if (!GetWindowRect(normal, &original_normal)) return 5;
    ShowWindow(maximized, SW_MAXIMIZE);
    MSG msg;
    int status;
    while ((status = GetMessageW(&msg, NULL, 0, 0)) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    fclose(out);
    return status < 0 ? 4 : (int)msg.wParam;
}
