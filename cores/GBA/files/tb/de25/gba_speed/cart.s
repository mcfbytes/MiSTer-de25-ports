@ SPDX-License-Identifier: GPL-3.0-or-later
@ The load of gba_speed.sh, run from the cartridge at WAITCNT 0x4317. Each phase leans on one kind of SDRAM access; the
@ word it stores at the end of EWRAM closes the phase in the bench's table.
	.arch armv4t
	.arm
	.text
	.global _start
_start:
	ldr	sp, =0x03007F00
	mov	r7, #0x04000000
	ldr	r0, =0x4317
	add	r1, r7, #0x200
	strh	r0, [r1, #4]
	ldr	r0, =0x0403			@ a picture, so the drawer runs too
	strh	r0, [r7]
	ldr	r12, =0x0203FFF8
	mov	r11, #0
	ldr	r10, =0x13579BDF

	.macro	mark
	add	r11, r11, #1
	str	r11, [r12]
	.endm
	.macro	rnd				@ r10: the next pseudo-random word
	eor	r10, r10, r10, lsl #13
	eor	r10, r10, r10, lsr #17
	eor	r10, r10, r10, lsl #5
	.endm
	mark
1:	@ 1: byte writes to EWRAM in a row, each a read and a write of the SDRAM word
	mov	r6, #0x02000000
	ldr	r5, =6000
1:	strb	r5, [r6], #1
	strb	r5, [r6], #1
	strb	r5, [r6], #1
	strb	r5, [r6], #1
	subs	r5, r5, #1
	bne	1b
	mark
	@ 2: halfword writes, never two in one word in a row
	mov	r6, #0x02000000
	ldr	r5, =6000
1:	strh	r5, [r6], #4
	strh	r5, [r6], #6
	strh	r5, [r6], #4
	strh	r5, [r6], #6
	subs	r5, r5, #1
	bne	1b
	mark
	@ 3: words read and written in blocks
	mov	r6, #0x02000000
	add	r8, r6, #0x10000
	ldr	r5, =3000
1:	ldmia	r6!, {r0-r3}
	stmia	r8!, {r0-r3}
	subs	r5, r5, #1
	bne	1b
	mark
	@ 4: words from anywhere in 8 MB of cartridge
	ldr	r5, =8000
	ldr	r9, =0x007FFFFC
1:	rnd
	and	r0, r10, r9
	add	r0, r0, #0x08000000
	ldr	r1, [r0]
	subs	r5, r5, #1
	bne	1b
	mark
	@ 5: cartridge and EWRAM in turn, bytes
	ldr	r5, =5000
	ldr	r8, =0x3FFFF
1:	rnd
	and	r0, r10, r9
	add	r0, r0, #0x08000000
	ldrb	r1, [r0]
	mov	r0, r10, lsr #14
	orr	r0, r0, #0x02000000
	cmp	r0, r12
	strccb	r1, [r0]
	subs	r5, r5, #1
	bne	1b
	mark
	@ 6: DMA 3, cartridge to EWRAM, words, then EWRAM to video RAM, halfwords
	mov	r5, #12
1:	ldr	r0, =0x08010000
	str	r0, [r7, #0xD4]
	ldr	r0, =0x02008000
	str	r0, [r7, #0xD8]
	ldr	r0, =0x84000800
	str	r0, [r7, #0xDC]
	ldr	r0, =0x02008000
	str	r0, [r7, #0xD4]
	ldr	r0, =0x06000000
	str	r0, [r7, #0xD8]
	ldr	r0, =0x80000800
	str	r0, [r7, #0xDC]
	subs	r5, r5, #1
	bne	1b
	mark
	@ 7: DMA 3, EWRAM to EWRAM, halfwords
	mov	r5, #8
1:	ldr	r0, =0x02000000
	str	r0, [r7, #0xD4]
	ldr	r0, =0x02020002
	str	r0, [r7, #0xD8]
	ldr	r0, =0x80000C00
	str	r0, [r7, #0xDC]
	subs	r5, r5, #1
	bne	1b
	mark
	@ 8: code run from EWRAM, with byte writes to EWRAM
	adr	r0, ram0
	ldr	r1, =0x02030000
	mov	r2, #16
1:	ldr	r3, [r0], #4
	str	r3, [r1], #4
	subs	r2, r2, #1
	bne	1b
	ldr	r1, =0x02030000
	ldr	r5, =6000
	mov	r6, #0x02000000
	mov	lr, pc
	bx	r1
	mark
	@ 9: code all over the cartridge: no line of it is in the 8 KB cache twice
	ldr	r5, =400
	ldr	r4, =0x08100000
1:	mov	lr, pc
	bx	r4
	subs	r5, r5, #1
	bne	1b
	mark
	@ 10: register reads without a pause: LDMs from IWRAM code, the case for GBA_BUS_REG
	adr	r0, ram1
	ldr	r1, =0x03000000
	mov	r2, #8
1:	ldr	r3, [r0], #4
	str	r3, [r1], #4
	subs	r2, r2, #1
	bne	1b
	ldr	r1, =0x03000000
	ldr	r5, =4000
	mov	lr, pc
	bx	r1
	mark
	@ 11: DMA 3 from a register to IWRAM, words, then halfwords
	mov	r5, #12
1:	str	r7, [r7, #0xD4]
	ldr	r0, =0x03001000
	str	r0, [r7, #0xD8]
	ldr	r0, =0x85000800
	str	r0, [r7, #0xDC]
	str	r7, [r7, #0xD4]
	ldr	r0, =0x03001000
	str	r0, [r7, #0xD8]
	ldr	r0, =0x81000800
	str	r0, [r7, #0xDC]
	subs	r5, r5, #1
	bne	1b
	mark
	mov	r0, #0
	str	r0, [r12]
	b	.

ram1:	ldmia	r7, {r0-r3}
	ldmia	r7, {r0-r3}
	ldmia	r7, {r0-r3}
	ldmia	r7, {r0-r3}
	ldmia	r7, {r0-r3}
	subs	r5, r5, #1
	bne	ram1
	bx	lr

ram0:	strb	r5, [r6], #1
	ldrb	r3, [r6, #64]
	strb	r3, [r6], #1
	subs	r5, r5, #1
	bne	ram0
	bx	lr
	.ltorg
	@ 0x100000: 64 hops of 1 KB + 4 bytes, back to the caller
	.org	0x100000
	.set	i, 0
	.rept	64
	add	r3, r3, r0
	eor	r2, r3, r0, lsl #3
	b	. + 1028
	.org	0x100000 + (i + 1) * 1036
	.set	i, i + 1
	.endr
	bx	lr
