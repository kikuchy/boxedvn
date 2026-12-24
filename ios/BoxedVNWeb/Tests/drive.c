#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <wchar.h>
#include <string.h>
static const char message[] = "BoxedVN Win32 D: read / replace";
static int result(const char *outcome) {
    FILE *status = fopen("Z:\\tmp\\bvn-viewport-result.txt", "w");
    if (status) { fprintf(status, "BVNVIEW BVNDRIVE %s\n", outcome); fclose(status); }
    return 0;
}
int WINAPI WinMain(HINSTANCE i, HINSTANCE p, LPSTR a, int s) {
    (void)i; (void)p; (void)a; (void)s;
    const wchar_t old[] = L"D:\\\x4f5c\x54c1.txt";
    const wchar_t tmp[] = L"D:\\\x4f5c\x54c1.tmp";
    char data[64] = {0};
    DWORD n = 0;
    HANDLE fd = CreateFileW(old, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (fd == INVALID_HANDLE_VALUE) return result("FAIL read existing");
    if (!ReadFile(fd, data, sizeof data, &n, NULL) || n != 11 || memcmp(data, "old fixture", 11)) return result("FAIL read existing content");
    CloseHandle(fd);
    fd = CreateFileW(tmp, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    if (fd == INVALID_HANDLE_VALUE || !WriteFile(fd, message, sizeof message, &n, NULL) || n != sizeof message) return result("FAIL write");
    CloseHandle(fd);
    if (!MoveFileExW(tmp, old, MOVEFILE_REPLACE_EXISTING)) return result("FAIL replace");
    fd = CreateFileW(old, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (fd == INVALID_HANDLE_VALUE || !ReadFile(fd, data, sizeof data, &n, NULL) || n != sizeof message || memcmp(data, message, n)) return result("FAIL reopen");
    CloseHandle(fd);
    Sleep(1800);
    result("PASS");
    Sleep(1800);
    return 0;
}
