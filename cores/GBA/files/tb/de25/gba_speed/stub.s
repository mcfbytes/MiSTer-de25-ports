@ SPDX-License-Identifier: GPL-3.0-or-later
@ The BIOS of gba_speed.sh: straight to the cartridge, once its cache is cleared (1,024 clocks) and the SDRAM is up.
	.arm
	b	start
	.org	0x18
	subs	pc, lr, #4
start:	mov	r0, #0x4000
1:	subs	r0, r0, #1
	bne	1b
	ldr	pc, =0x08000000
	.ltorg
	.org	0x100
