#!/usr/bin/env bash
# Check real interpreter dispatch and guest signal delivery, not just whether
# the native process stays up.
set -eu
host=${1:?path to boxedwin}
run=$(mktemp -d)
trap 'rm -rf -- "$run"' EXIT
mkdir "$run/root"
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy

for protection in 0 1; do
    as --32 --defsym protection="$protection" -o "$run/test.o" <<'ASM'
.global _start
.text
_start:
    movl $7, %eax
    movl $9, %ecx
    lock cmpxchgl %ecx, value
    jne fail
    cmpl $9, value
    jne fail
    xorl %eax, %eax
    lock cmpxchgl %ecx, value
    je fail
    cmpl $9, %eax
    jne fail

    # Install a guest SIGSEGV handler using the i386 rt_sigaction ABI.
    movl $174, %eax
    movl $11, %ebx
    movl $action, %ecx
    xorl %edx, %edx
    movl $8, %esi
    int $0x80
    testl %eax, %eax
    jne fail

    # Create an ordinary guest data page; then revoke write access or unmap it.
    movl $192, %eax
    xorl %ebx, %ebx
    movl $4096, %ecx
    movl $3, %edx
    movl $0x22, %esi
    movl $-1, %edi
    xorl %ebp, %ebp
    int $0x80
    cmpl $-4095, %eax
    jae fail
    movl %eax, %edi
    movl $7, (%edi)
    movl %edi, %ebx
    movl $4096, %ecx
.if protection
    movl $125, %eax
    movl $1, %edx
.else
    movl $91, %eax
.endif
    int $0x80
    testl %eax, %eax
    jne fail
    movl $8, %eax
    movl $9, %ecx
    stc
faulting:
    lock cmpxchgl %ecx, (%edi)
fail:
    movl $1, %eax
    movl $1, %ebx
    int $0x80

handler:
    cmpl $11, 4(%esp)
    jne fail
    movl 8(%esp), %edx
    cmpl $(protection+1), 8(%edx)
    jne fail
    cmpl %edi, 12(%edx)
    jne fail
    movl 12(%esp), %edx
    cmpl $14, 0x44(%edx)
    jne fail
    movl 0x48(%edx), %eax
    andl $3, %eax
    cmpl $(protection+2), %eax
    jne fail
    cmpl $faulting, 0x4c(%edx)
    jne fail
    cmpl $8, 0x40(%edx)
    jne fail
    testl $1, 0x54(%edx)
    jz fail
.if protection
    cmpl $7, (%edi)
    jne fail
.endif
    movl $1, %eax
    xorl %ebx, %ebx
    int $0x80

.data
.p2align 2
value:
    .long 7
action:
    .long handler, 4, 0, 0, 0
ASM
    ld -m elf_i386 "$run/test.o" -o "$run/root/test"
    status=0
    "$host" -root "$run/root" -nozip /test >"$run/log" 2>&1 || status=$?
    cat "$run/log"
    test "$status" -eq 0
    grep -Fxq 'Boxedwine shutdown' "$run/log"
    grep -Fxq 'BOXEDWIN_GUEST_EXIT status=0' "$run/log"
done
