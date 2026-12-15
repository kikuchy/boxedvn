.global _start
.text
_start:
    cld
    mov $2000000, %ecx
    xor %eax, %eax
1:  add $3, %eax
    dec %ecx
    jnz 1b
    cmp $6000000, %eax
    jne fail

    # x87, MMX, SSE, SSE2
    fld1
    fld1
    faddp
    fistpl buffer
    cmpl $2, buffer
    jne fail
    movd %eax, %mm0
    paddd %mm0, %mm0
    movd %mm0, %edx
    emms
    cmp $12000000,%edx
    jne fail
    xorps %xmm0,%xmm0
    movd %eax,%xmm0
    paddd %xmm0,%xmm0
    movd %xmm0,%ebx
    cmp %edx,%ebx
    jne fail

    # Page crossings, aliasing in each direction, and wrap-free final counts.
    mov $buffer+4094,%esi
    movl $0x89abcdef,(%esi)
    lea 4(%esi),%edi
    mov $8192,%ecx
    rep movsl
    cmpl $0x89abcdef,-4(%edi)
    jne fail
    std
    mov %esi,%edi
    dec %edi
    mov $8192,%ecx
    rep movsb
    cld
    cmpb $0xef,1(%edi)
    jne fail

    mov $256,%ebp
2:  mov $buffer,%esi
    mov $buffer+262144,%edi
    mov $65536,%ecx
    rep movsl
    dec %ebp
    jnz 2b
    cmpl $0x89abcdef,buffer+262144+4094
    jne fail
    mov $4,%eax
    mov $1,%ebx
    mov $pass,%ecx
    mov $10,%edx
    int $0x80
    xor %ebx,%ebx
    jmp exit
fail:
    mov $1,%ebx
exit:
    mov $1,%eax
    int $0x80
pass: .ascii "IA32 PASS\n"
.bss
.align 4096
buffer: .skip 524288
