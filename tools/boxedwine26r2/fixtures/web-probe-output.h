#pragma once
#include <string.h>

// Test-only output: the web launcher may not attach a Win32 console.
static void probeMessage(const char *line) {
    int result;
    __asm__ volatile("int $0x80" : "=a"(result) :
                     "a"(4), "b"(2), "c"(line), "d"(strlen(line)) : "memory","cc");
}
