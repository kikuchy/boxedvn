#pragma once
#include <windows.h>
#include "boxedpen.h"

// 32-bit WinTab LOGCONTEXT layout, with the encoding-dependent name split out.
typedef struct {
    UINT options, status, locks, base, device, rate;
    DWORD data, mode, move, down, up;
    LONG in[3], extent[3], origin[3], output[3];
    DWORD sensitivity[3];
    BOOL system;
    LONG sysOrigin[2], sysExtent[2];
    DWORD sysSensitivity[2];
} Settings;
typedef struct { WCHAR name[40]; Settings s; } ContextW;
typedef struct { CHAR name[40]; Settings s; } ContextA;
_Static_assert(sizeof(ContextW)==212 && sizeof(ContextA)==172 && sizeof(void*)==4,"WinTab IA-32");
