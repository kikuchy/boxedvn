#!/usr/bin/env bash
# The host shutdown marker only documents SDL cleanup. Check that a guest
# failure cannot be mistaken for success, even when the marker is present.
set -eu
host=${1:?path to boxedwin}
run=$(mktemp -d)
trap 'rm -rf -- "$run"' EXIT
mkdir "$run/root"
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy

check_exit() {
    local syscall=$1 code=$2 status=0
    as --32 -o "$run/exit.o" <<ASM
.global _start
.text
_start:
    mov \$$syscall, %eax
    mov \$$code, %ebx
    int \$0x80
ASM
    ld -m elf_i386 "$run/exit.o" -o "$run/root/test"
    "$host" -root "$run/root" -nozip /test >"$run/log" 2>&1 || status=$?
    cat "$run/log"
    test "$status" -eq "$code"
    grep -Fxq 'Boxedwine shutdown' "$run/log"
    grep -Fxq "BOXEDWIN_GUEST_EXIT status=$code" "$run/log"
}

check_exit 1 0       # sys_exit from the final thread
check_exit 252 37    # sys_exit_group, deliberately nonzero
