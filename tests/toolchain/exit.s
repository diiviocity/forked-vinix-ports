	.text
	.globl _start
_start:
	mov $60, %eax
	mov $23, %edi
	syscall
