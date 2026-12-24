#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
static DWORD pid;
static HWND window;
static int width, height;

static BOOL CALLBACK find_window(HWND candidate, LPARAM center) {
    DWORD owner = 0;
    GetWindowThreadProcessId(candidate, &owner);
    if (owner != pid || !IsWindowVisible(candidate)) return TRUE;
    if (!window && !GetWindow(candidate, GW_OWNER) &&
            (GetWindowLongPtrW(candidate, GWL_STYLE) & WS_MAXIMIZEBOX)) {
        window = candidate;
    } else if (center && candidate != window) {
        RECT bounds;
        if (GetWindowTextLengthW(candidate) > 0 && GetWindowRect(candidate, &bounds)) {
            const int x = max(0, (width - (bounds.right-bounds.left))/2);
            const int y = max(0, (height - (bounds.bottom-bounds.top))/2);
            if (bounds.left != x || bounds.top != y)
                SetWindowPos(candidate, NULL, x, y, 0, 0, SWP_NOSIZE|SWP_NOZORDER|SWP_NOACTIVATE);
        }
    }
    return TRUE;
}

static void report(DWORD error) {
    RECT r = {0};
    if (window) GetWindowRect(window, &r);
    FILE *f = fopen("Z:\\tmp\\bvn-viewport-result.txt", "w");
    if (!f) return;
    fprintf(f, "BVNVIEW requested=%dx%d window=%ldx%ld origin=%ld,%ld backing=%dx%d code=%lu\n",
        width,height,r.right-r.left,r.bottom-r.top,r.left,r.top,
        GetSystemMetrics(SM_CXSCREEN),GetSystemMetrics(SM_CYSCREEN),error);
    fclose(f);
}

int WINAPI WinMain(HINSTANCE instance, HINSTANCE previous, LPSTR args, int show) {
    (void)instance; (void)previous; (void)args; (void)show;
    STARTUPINFOW startup = {0}; PROCESS_INFORMATION child = {0};
    startup.cb = sizeof startup;
    wchar_t command[] = L"\"C:\\files\\sai2.exe\"";
    if (!CreateProcessW(L"C:\\files\\sai2.exe", command, NULL, NULL, FALSE, 0, NULL,
            L"C:\\files", &startup, &child)) {
        FILE *f = fopen("Z:\\tmp\\bvn-viewport-result.txt", "w");
        if (f) { fprintf(f, "BVNVIEW SAI launch failed: %lu\n", GetLastError()); fclose(f); }
        return 1;
    }
    CloseHandle(child.hThread); pid = child.dwProcessId;
    int appliedW = 0, appliedH = 0, previousW = 0, previousH = 0;
    while (WaitForSingleObject(child.hProcess, 180) == WAIT_TIMEOUT) {
        FILE *f = fopen("Z:\\tmp\\bvn-viewport.txt", "r");
        if (f) {
            int w, h;
            if (fscanf(f, "%d %d", &w, &h) == 2 && w >= 640 && w <= 2560 && h >= 480 && h <= 2560) {
                width = w; height = h;
            }
            fclose(f);
        }
        if (!width || !height) continue;
        if (window && !IsWindow(window)) { window = NULL; appliedW = 0; }
        const BOOL changed = width != previousW || height != previousH;
        previousW = width; previousH = height;
        if (!window || changed) EnumWindows(find_window, TRUE);
        if (!window) { if (changed) report(0); continue; }
        if (width == appliedW && height == appliedH) continue;
        if (!appliedW) {
            if (IsZoomed(window)) ShowWindow(window, SW_RESTORE);
            LONG_PTR style = GetWindowLongPtrW(window, GWL_STYLE);
            SetWindowLongPtrW(window, GWL_STYLE, style & ~(WS_CAPTION|WS_THICKFRAME|WS_MAXIMIZE));
        }
        const BOOL ok = SetWindowPos(window, NULL, 0, 0, width, height,
            SWP_FRAMECHANGED|SWP_NOZORDER|SWP_NOACTIVATE|SWP_SHOWWINDOW);
        report(ok ? 0 : GetLastError());
        appliedW = width; appliedH = height;
    }
    CloseHandle(child.hProcess);
    return 0;
}
