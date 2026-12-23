/* WineHQ #59766 regression probe. Run in a disposable Windows/Wine prefix. */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>
#include <stddef.h>
#include <wchar.h>

typedef NTSTATUS (NTAPI *SetInfo)(HANDLE, IO_STATUS_BLOCK *, void *, ULONG, FILE_INFORMATION_CLASS);
typedef NTSTATUS (NTAPI *QueryObject)(HANDLE, ULONG, void *, ULONG, ULONG *);
typedef struct { BOOLEAN replace; HANDLE root; ULONG bytes; WCHAR name[260]; } Rename;

static int rename_case(SetInfo set, QueryObject query, const WCHAR *src, const WCHAR *request,
                       const WCHAR *destination, BOOL replace, NTSTATUS expected)
{
    static const char content[] = "edit history payload";
    char check[sizeof(content)] = {0};
    DWORD n = 0;
    HANDLE f = CreateFileW(src, GENERIC_WRITE | DELETE, FILE_SHARE_READ | FILE_SHARE_DELETE,
                           NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    Rename args = {0};
    IO_STATUS_BLOCK io = {0};
    ULONG bytes = 0;
    union { UNICODE_STRING name; char buf[1024]; } actual;
    NTSTATUS status;
    if (f == INVALID_HANDLE_VALUE) return 1;
    if (!WriteFile(f, content, sizeof(content), &n, NULL) || n != sizeof(content) || !FlushFileBuffers(f))
    {
        CloseHandle(f);
        return 1;
    }
    status = query(f, 1, &actual, sizeof(actual), &bytes);
    printf("QUERY status=%08lx name=%.*ls\n", (unsigned long)status,
           status ? 0 : actual.name.Length / 2, status ? L"" : actual.name.Buffer);
    args.replace = replace;
    args.bytes = wcslen(request) * sizeof(WCHAR);
    memcpy(args.name, request, args.bytes);
    status = set(f, &io, &args, offsetof(Rename, name) + args.bytes, (FILE_INFORMATION_CLASS)10);
    CloseHandle(f);
    printf("RENAME [%ls] status=%08lx expected=%08lx\n", request,
           (unsigned long)status, (unsigned long)expected);
    if (status != expected) return 1;
    if (status) return GetFileAttributesW(src) == INVALID_FILE_ATTRIBUTES;
    if (GetFileAttributesW(src) != INVALID_FILE_ATTRIBUTES) return 1;
    f = CreateFileW(destination, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return 1;
    BOOL ok = ReadFile(f, check, sizeof(check), &n, NULL);
    CloseHandle(f);
    return !ok || n != sizeof(content) || memcmp(check, content, sizeof(content));
}

int main(void)
{
    HMODULE dll = GetModuleHandleW(L"ntdll.dll");
    SetInfo set = (SetInfo)GetProcAddress(dll, "NtSetInformationFile");
    QueryObject query = (QueryObject)GetProcAddress(dll,"NtQueryObject");
    int failure = 0;
    if (!set || !query) return 1;
    if (!CreateDirectoryW(L"C:\\bvn-history-probe", NULL) && GetLastError() != ERROR_ALREADY_EXISTS) return 1;
    if (!SetCurrentDirectoryW(L"C:\\windows")) return 1;
    DeleteFileW(L"C:\\bvn-history-probe\\relative.dat");
    DeleteFileW(L"C:\\bvn-history-probe\\absolute.dat");
    failure |= rename_case(set, query, L"C:\\bvn-history-probe\\absolute.tmp",
                           L"\\??\\C:\\bvn-history-probe\\absolute.dat",
                           L"C:\\bvn-history-probe\\absolute.dat", FALSE, 0);
    failure |= rename_case(set, query, L"C:\\bvn-history-probe\\relative.tmp", L"relative.dat",
                           L"C:\\bvn-history-probe\\relative.dat", FALSE, 0);
    if (!failure) {
        failure |= rename_case(set, query, L"C:\\bvn-history-probe\\collision.tmp", L"relative.dat",
                               L"C:\\bvn-history-probe\\relative.dat", FALSE, 0xc0000035);
        failure |= rename_case(set, query, L"C:\\bvn-history-probe\\replace.tmp", L"relative.dat",
                               L"C:\\bvn-history-probe\\relative.dat", TRUE, 0);
    }
    failure |= rename_case(set, query, L"C:\\bvn-history-probe\\invalid.tmp", L"..\\escape.dat",
                           L"C:\\escape.dat", TRUE, 0xc000003b);
    puts(failure ? "RENAME_PROBE_FAIL" : "RENAME_PROBE_PASS");
    return failure;
}
