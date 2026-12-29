@ SPDX-License-Identifier: GPL-3.0-or-later
@ The program of gba_core.sh, loaded as the BIOS. PART 0: every I/O register, written and read back in all widths.
@ PART 1: memories, picture modes, sound, timers, DMA, interrupts. PART 2: a loop to take a savestate of.
	.arch armv4t
	.arm
	.text
_start:
	b	start
	b	.
	b	.
	b	.
	b	.
	nop
	b	irq
	b	.

irq:	@ acknowledge what is pending, count it at the start of IWRAM
	stmfd	sp!, {r0-r3}
	mov	r0, #0x04000000
	add	r0, r0, #0x200
	ldrh	r1, [r0, #2]
	strh	r1, [r0, #2]
	mov	r2, #0x03000000
	ldr	r3, [r2]
	add	r3, r3, r1
	add	r3, r3, #0x10000
	str	r3, [r2]
	ldmfd	sp!, {r0-r3}
	subs	pc, lr, #4

start:
	msr	cpsr_c, #0xD2
	ldr	sp, =0x03007FA0
	msr	cpsr_c, #0xDF
	ldr	sp, =0x03007F00
	mov	r0, #0x03000000
	mov	r1, #0
	str	r1, [r0]
	mov	r10, #0x02000000		@ the log
	.if PART == 0
	b	regs
	.elseif PART == 1
	b	video
	.else
	b	state
	.endif

log:	str	r0, [r10], #4
	bic	r10, r10, #0x30000		@ 64 KB ring
	bx	lr

@ ---------------------------------------------------------------- the registers
regs:	ldr	r9, =patterns
1:	ldr	r8, [r9], #4
	cmp	r8, #1
	beq	done
	mov	r7, #0x04000000
	mov	r6, #0
2:	mov	r0, r8
	tst	r6, #2
	movne	r0, r8, lsr #16
	cmp	r6, #0xBA			@ no DMA starts
	cmpne	r6, #0xC6
	cmpne	r6, #0xD2
	cmpne	r6, #0xDE
	biceq	r0, r0, #0x8000
	mov	r1, #0x208			@ interrupts stay off
	cmp	r6, r1
	moveq	r0, #0
	strh	r0, [r7, r6]
	add	r6, r6, #2
	cmp	r6, #0x300			@ POSTFLG and HALTCNT are not written
	blt	2b
	@ single bytes over some of them
	mov	r0, #0x3C
	strb	r0, [r7, #0x08]
	strb	r0, [r7, #0x49]
	strb	r0, [r7, #0x50]
	strb	r0, [r7, #0x63]
	strb	r0, [r7, #0x81]
	strb	r0, [r7, #0x90]
	mov	r6, #0
3:	ldr	r0, [r7, r6]
	bl	log
	add	r6, r6, #4
	cmp	r6, #0x400
	blt	3b
	mov	r6, #0
4:	ldrh	r0, [r7, r6]
	bl	log
	add	r6, r6, #2
	cmp	r6, #0x400
	blt	4b
	mov	r6, #0
5:	ldrb	r0, [r7, r6]
	bl	log
	add	r6, r6, #1
	cmp	r6, #0x400
	blt	5b
	add	r1, r7, #0x800			@ the memory control mirror and unmapped space
	ldr	r0, [r1]
	bl	log
	add	r1, r7, #0x10000
	ldr	r0, [r1]
	bl	log
	b	1b

@ ---------------------------------------------------------------- the picture
fill:	@ r0 from, r1 bytes: a pseudo-random fill, r11 its state
1:	add	r11, r11, r11, lsl #2
	add	r11, r11, #0x3D
	eor	r11, r11, r11, ror #13
	str	r11, [r0], #4
	subs	r1, r1, #4
	bgt	1b
	bx	lr
back:	@ r0 from, r1 words, read back in three widths
	mov	r12, lr
	mov	r5, r0
	mov	r4, r1
1:	ldr	r0, [r5]
	bl	log
	ldrh	r0, [r5, #2]
	bl	log
	ldrb	r0, [r5, #1]
	bl	log
	add	r5, r5, #4
	subs	r4, r4, #1
	bgt	1b
	bx	r12
lines:	@ r0 lines to wait
1:	ldrh	r1, [r7, #6]
2:	ldrh	r2, [r7, #6]
	cmp	r1, r2
	beq	2b
	subs	r0, r0, #1
	bgt	1b
	bx	lr

video:	mov	r7, #0x04000000
	ldr	r11, =0x1234567
	mov	r0, #0x80			@ forced blank
	strh	r0, [r7]
	mov	r0, #0x06000000
	mov	r1, #0x1000
	bl	fill
	ldr	r0, =0x06008000
	mov	r1, #0x800
	bl	fill
	ldr	r0, =0x06010000
	mov	r1, #0x1000
	bl	fill
	mov	r0, #0x05000000
	mov	r1, #0x400
	bl	fill
	mov	r0, #0x07000000
	mov	r1, #0x400
	bl	fill
	ldr	r0, =0x03000100
	mov	r1, #0x100
	bl	fill
	@ halfword and byte writes into each memory
	ldr	r1, =0x06000040
	ldr	r2, =0x06010040
	mov	r3, #0x05000000
	mov	r4, #0x07000000
	ldr	r5, =0x03000140
	ldr	r0, =0xBEEF
	strh	r0, [r1, #2]
	strh	r0, [r2, #2]
	strh	r0, [r3, #2]
	strh	r0, [r4, #2]
	strh	r0, [r5, #2]
	strb	r0, [r1, #9]
	strb	r0, [r2, #9]
	strb	r0, [r3, #9]
	strb	r0, [r4, #9]
	strb	r0, [r5, #9]
	mov	r0, #0x06000000
	mov	r1, #48
	bl	back
	ldr	r0, =0x06010000
	mov	r1, #48
	bl	back
	mov	r0, #0x05000000
	mov	r1, #24
	bl	back
	ldr	r0, =0x05000200
	mov	r1, #24
	bl	back
	mov	r0, #0x07000000
	mov	r1, #48
	bl	back
	ldr	r0, =0x03000100
	mov	r1, #48
	bl	back
	mov	r0, #0x08000000			@ the cartridge, in sequence and not
	mov	r1, #48
	bl	back
	ldr	r0, =0x08012340
	mov	r1, #8
	bl	back
	@ sprites that show: spread over the first lines, every shape and mode
	mov	r0, #0x07000000
	mov	r1, #0
	mov	r2, #0
1:	add	r3, r1, r1, lsl #1
	and	r3, r3, #0x3F
	and	r4, r1, #7
	orr	r3, r3, r4, lsl #13		@ shape, colours
	and	r4, r1, #1
	orr	r3, r3, r4, lsl #8		@ rotation
	tst	r1, #4
	orrne	r3, r3, #0x400			@ blended
	tst	r1, #16
	orrne	r3, r3, #0x1000			@ mosaic
	strh	r3, [r0], #2
	mov	r3, r1, lsl #3
	and	r4, r1, #3
	orr	r3, r3, r4, lsl #14
	and	r4, r1, #7
	orr	r3, r3, r4, lsl #9
	strh	r3, [r0], #2
	mov	r3, r1, lsl #1
	orr	r3, r3, r1, lsl #10
	strh	r3, [r0], #2
	mov	r3, #0x100
	add	r3, r3, r1, lsl #2
	strh	r3, [r0], #2			@ the matrices' words
	add	r1, r1, #1
	cmp	r1, #48
	blt	1b
	@ sound: the four channels and both FIFOs on timer 0
	mov	r0, #0x80
	strh	r0, [r7, #0x84]
	ldr	r0, =0xBB0EFF77
	str	r0, [r7, #0x80]
	ldr	r0, =0xF3801F27
	str	r0, [r7, #0x60]
	ldr	r0, =0x0000C700
	str	r0, [r7, #0x64]
	ldr	r0, =0x0000A380
	str	r0, [r7, #0x68]
	ldr	r0, =0x0000C680
	str	r0, [r7, #0x6C]
	add	r0, r7, #0x90
	mov	r1, #16
	bl	fill
	mov	r0, #0x80
	strh	r0, [r7, #0x70]
	mov	r0, #0x2000
	strh	r0, [r7, #0x72]
	mov	r0, #0x8700
	strh	r0, [r7, #0x74]
	ldr	r0, =0x0000F300
	str	r0, [r7, #0x78]
	ldr	r0, =0x00008022
	str	r0, [r7, #0x7C]
	@ timers, a cascade among them, with interrupts
	ldr	r0, =0x00C0FF80
	str	r0, [r7, #0x100]
	ldr	r0, =0x00C4FFF0
	add	r1, r7, #0x104
	str	r0, [r1]
	ldr	r0, =0x0081F000
	str	r0, [r1, #4]
	@ DMA 1 feeds FIFO A from the cartridge, DMA 0 rewrites a scroll register at every hblank, DMA 3 copies at once
	mov	r0, #0x08000000
	str	r0, [r7, #0xBC]
	add	r0, r7, #0xA0
	str	r0, [r7, #0xC0]
	ldr	r0, =0xB6400004
	str	r0, [r7, #0xC4]
	ldr	r0, =0x03000100
	str	r0, [r7, #0xB0]
	add	r0, r7, #0x10
	str	r0, [r7, #0xB4]
	ldr	r0, =0xA6600002
	str	r0, [r7, #0xB8]
	ldr	r0, =0x08000100
	str	r0, [r7, #0xD4]
	ldr	r0, =0x02020000
	str	r0, [r7, #0xD8]
	ldr	r0, =0xC4000040
	str	r0, [r7, #0xDC]
	@ interrupts: vblank, hblank, vcount, timers 0 and 1, DMA 3
	mov	r0, #0x0A00
	orr	r0, r0, #0x38
	strh	r0, [r7, #4]
	add	r1, r7, #0x200
	ldr	r0, =0x081F
	strh	r0, [r1]
	mov	r0, #1
	strh	r0, [r1, #8]
	msr	cpsr_c, #0x5F
	@ backgrounds, windows, mosaic, blending
	ldr	r0, =0x1041104C
	str	r0, [r7, #0x08]
	ldr	r0, =0xD0C39042
	str	r0, [r7, #0x0C]
	ldr	r0, =0x00300011
	str	r0, [r7, #0x14]
	ldr	r0, =0xFFF00123
	str	r0, [r7, #0x20]
	ldr	r0, =0x01000020
	str	r0, [r7, #0x24]
	ldr	r0, =0x00001200
	str	r0, [r7, #0x28]
	ldr	r0, =0xFFFFF000
	str	r0, [r7, #0x2C]
	ldr	r0, =0x002000E0
	str	r0, [r7, #0x30]
	ldr	r0, =0x0110FFF0
	str	r0, [r7, #0x34]
	ldr	r0, =0x10904070
	str	r0, [r7, #0x40]
	ldr	r0, =0x003F0A28
	str	r0, [r7, #0x44]
	ldr	r0, =0x372B3F1D
	str	r0, [r7, #0x48]
	ldr	r0, =0x2132
	strh	r0, [r7, #0x4C]
	ldr	r0, =0x080C3F41
	str	r0, [r7, #0x50]
	ldr	r9, =modes
2:	ldr	r0, [r9], #4
	cmp	r0, #0
	beq	3f
	strh	r0, [r7]
	mov	r0, r0, lsr #16
	strh	r0, [r7, #0x50]
	mov	r0, #7
	bl	lines
	b	2b
3:	mov	r0, #0x03000000
	ldr	r0, [r0]
	bl	log
	b	done

@ ---------------------------------------------------------------- something for a savestate
state:	mov	r7, #0x04000000
	ldr	r11, =0x7654321
	mov	r0, #0x06000000
	mov	r1, #0x100
	bl	fill
	mov	r0, #0x05000000
	mov	r1, #0x40
	bl	fill
	mov	r0, #0x07000000
	mov	r1, #0x40
	bl	fill
	ldr	r0, =0x1F41
	strh	r0, [r7]
	ldr	r0, =0x00800000
	add	r1, r7, #0x100
	str	r0, [r1]
	ldr	r0, =0x003F0A28
	str	r0, [r7, #0x48]
	mov	r8, #0
1:	add	r8, r8, #1
	mov	r0, r8
	bl	log
	ldr	r0, [r7, #0x48]
	bl	log
	ldr	r0, [r1, #0]
	str	r0, [r7, #0x10]
	b	1b

done:	ldr	r0, =0x0600D07E			@ the bench ends on this word
	ldr	r1, =0x0203FFFC
	str	r0, [r1]
	b	.
	.ltorg

patterns:
	.word	0xFFFFFFFF, 0x00000000, 0x5A5AA5A5, 1
modes:	@ DISPCNT, BLDCNT
	.word	0x3F41FF40, 0x3F417F00, 0x3F81FF41, 0x3FC1FF42, 0x00001F43, 0x3F411F54, 0x3F41FF45, 0
	.org	0x1000
