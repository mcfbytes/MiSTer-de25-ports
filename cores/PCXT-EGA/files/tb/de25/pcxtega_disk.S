# SPDX-License-Identifier: GPL-3.0-or-later
# The guest of tb/de25/pcxtega_disk.sh: 8088 code of our own, no BIOS. It copies sectors on the hard disk (the XTIDE card's
# registers at 300h, polled) and the floppy (DMA and IRQ 6), reads the copies back and compares them.
# Reports: 378h the operation it starts, 37Ah an error, 379h a sum over the BIOS area EC00 (low, high), 37Bh the end.
	.code16
	.ifndef MB
	.set MB, 4				# sectors of a block, --defsym MB=
	.endif
	.arch i8086, nojumps
	.text
start:	cli
	cld
	movw $0xA0, %dx				# the 128 KB video window at 80000h, NMI off
	movb $8, %al
	outb %al, %dx
	xorw %ax, %ax
	movw %ax, %ds
	movw %ax, %es
	movw %ax, %ss
	movw $0x7000, %sp
	movw $irq6, 0x38
	movw $0xF000, 0x3A
	movw $dummy, 0x3C
	movw $0xF000, 0x3E
	movb $0, 0x500
	movb $0x13, %al
	outb %al, $0x20
	movb $8, %al
	outb %al, $0x21
	movb $9, %al
	outb %al, $0x21
	movb $0xBF, %al
	outb %al, $0x21
	movb $0x99, %al			# as a PC's BIOS: port B out, bit 6 lets the keyboard go
	outb %al, $0x63
	movb $0x48, %al
	outb %al, $0x61
	sti
	movw $0x3F2, %dx			# the floppy controller: reset, motor 0, DMA on
	xorb %al, %al
	outb %al, %dx
	movb $0x1C, %al
	outb %al, %dx
	call fwait
	movb $8, %al				# sense interrupt status
	call fout
	call fin
	call fin
	movw $0x3F7, %dx
	xorb %al, %al
	outb %al, %dx
	movb $3, %al				# specify: 1 ms steps, DMA
	call fout
	movb $0xFF, %al
	call fout
	movb $2, %al
	call fout
	call bsy				# the host's answer to the reset
	movw $0x302, %dx			# set multiple mode: blocks of MB
	movb $MB, %al
	outb %al, %dx
	movb $0xC6, %al
	call icmd
	call bsy
	movw $table, %si
next:	movw $0, 0x50A				# loops between the registers and the command
	cs lodsb				# operation, sectors, first sector, buffer
	orb %al, %al
	jz sum
	movb %al, 0x502
	movw $0x378, %dx
	outb %al, %dx
	cs lodsb
	movb %al, 0x504
	cs lodsw
	movw %ax, 0x506
	cs lodsw
	movw %ax, 0x508
	movw %ax, %es
	pushw %si
	movb 0x502, %al
	cmpb $1, %al
	jne 1f
	jmp hdrd
1:	cmpb $2, %al
	jne 1f
	jmp hdwr
1:	cmpb $3, %al
	jne 1f
	jmp fdrd
1:	cmpb $4, %al
	jne 1f
	jmp fdwr
1:	cmpb $6, %al
	jne 1f
	jmp srst
1:	cmpb $7, %al
	jne 1f
	jmp race
1:	cmpb $8, %al
	jne 1f
	jmp race
1:	cmpb $9, %al
	jne 1f
	jmp hdwr
1:	cmpb $10, %al
	jne 1f
	jmp srcmd
1:	cmpb $11, %al
	jb 1f
	jmp gap
1:	# 5: compare the buffer with the one 4 KB behind it
	pushw %ds
	movw %es, %ax
	movw %ax, %ds
	addw $0x400, %ax
	movw %ax, %es
	xorw %si, %si
	xorw %di, %di
	movw %si, %cx
	ss movb 0x504, %ch
	repe cmpsw
	popw %ds
	je done
	movb $0xC5, %al
	jmp err
done:	popw %si
	jmp next
sum:	movw $0xEC00, %ax
	movw %ax, %ds
	xorw %si, %si
	xorw %bx, %bx
	movw $256, %cx
1:	lodsw
	rolw $1, %bx
	addw %ax, %bx
	loop 1b
	xorw %ax, %ax
	movw %ax, %ds
	movw $0x379, %dx
	movb %bl, %al
	outb %al, %dx
	movb %bh, %al
	outb %al, %dx
	movw $0x37B, %dx
	outb %al, %dx
2:	incw 0x510				# a guest that lives on: the bench counts its bus cycles
	jmp 2b

err:	movw $0x37A, %dx
	outb %al, %dx
	hlt
	jmp err

# the hard disk. 0x504 sectors from 0x506, blocks of 1 or (above one sector) of MB
hdregs:	movw $0x302, %dx
	movb 0x504, %al
	outb %al, %dx
	incw %dx
	movb 0x506, %al
	outb %al, %dx
	incw %dx
	movb 0x507, %al
	outb %al, %dx
	incw %dx
	xorb %al, %al
	outb %al, %dx
	movw 0x50A, %cx
	jcxz 2f
1:	loop 1b
2:	ret
icmd:	movb %al, %ah				# the command in al, to the master
	movw $0x306, %dx
	movb $0xE0, %al
	outb %al, %dx
	incw %dx
	movb %ah, %al
	outb %al, %dx
	ret
bsy:	xorw %cx, %cx				# until BSY falls; al = the status
	movb $64, %bl
	movw $0x307, %dx
1:	inb %dx, %al
	testb $0x80, %al
	jz 2f
	loop 1b
	decb %bl
	jnz 1b
	movb $0xB5, %al
	jmp err
2:	testb $1, %al
	jnz 3f
	ret
3:	movb $0xE1, %al
	jmp err
drq:	call bsy
	testb $8, %al
	jnz 1f
	movb $0xD0, %al
	jmp err
1:	xorw %cx, %cx				# this block's sectors to bh, its words to cx
	movb $1, %ch
	cmpb $1, 0x504
	je 2f
	movb 0x505, %ch
	cmpb $MB, %ch
	jbe 2f
	movb $MB, %ch
2:	subb %ch, 0x505
	movw $0x300, %dx
	ret
hdrd:	call hdregs
	movb 0x504, %al
	movb %al, 0x505
	movb $0x20, %al
	cmpb $1, 0x504
	je 1f
	movb $0xC4, %al
1:	call icmd
	xorw %di, %di
2:	call drq
3:	inb %dx, %al				# the low byte latches the high one, which is at 308h
	movb %al, %ah
	xorb $8, %dl
	inb %dx, %al
	xorb $8, %dl
	xchgb %al, %ah
	stosw
	loop 3b
	cmpb $0, 0x505
	jne 2b
	call bsy
	jmp done
hdwr:	call hdregs
	movb 0x504, %al
	movb %al, 0x505
	movb $0x30, %al
	cmpb $1, 0x504
	je 1f
	movb $0xC5, %al
1:	call icmd
	xorw %di, %di
2:	call drq
3:	es movw (%di), %ax
	incw %di
	incw %di
	xchgb %al, %ah
	xorb $8, %dl
	outb %al, %dx
	xorb $8, %dl
	movb %ah, %al
	outb %al, %dx
	loop 3b
	cmpb $0, 0x505
	jne 2b
	cmpb $9, 0x502
	je 4f
	call bsy
	jmp done
# 7, 8, 9: a second command 8 sectors on while the first is still BSY, which no driver should do:
# a read then a read, a read then a write, a write then a read; 10: a reset, then a read
srcmd:	movw $0x30E, %dx
	movb $4, %al
	outb %al, %dx
	movw $40, %cx
1:	loop 1b
	xorb %al, %al
	outb %al, %dx
	jmp 4f
# 11, 12: 7 and 8 with a wait between the registers of the second command and the command
gap:	call hdregs
	movw $1000, 0x50A
	subb $4, 0x502
	jmp 7f
race:	call hdregs
7:	movb $0xC4, %al
	call icmd
4:	movw $3000, %cx
5:	loop 5b
	addw $8, 0x506
	cmpb $8, 0x502
	je 6f
	jmp hdrd
6:	movb $2, 0x502
	jmp hdwr
# 6: a read, and 0x506 loops later the drive's software reset (30Eh); the data may be on its way
srst:	movw 0x506, %cx
	pushw %cx
	movw $1, 0x506
	call hdregs
	movb $0xC4, %al
	call icmd
	popw %cx
1:	loop 1b
	movw $0x30E, %dx
	movb $4, %al
	outb %al, %dx
	movw $40, %cx
2:	loop 2b
	xorb %al, %al
	outb %al, %dx
	movw $20000, %cx			# the host's late words must have come and gone
3:	loop 3b
	call bsy
	movw $0x302, %dx
	movb $MB, %al
	outb %al, %dx
	movb $0xC6, %al
	call icmd
	call bsy
	jmp done

# the floppy: 0x504 sectors from cylinder:head/sector of 0x506 (9 a track, sector numbers from 1), one command
fdrd:	movw $0x46E6, %bx
	jmp 1f
fdwr:	movw $0x4AC5, %bx
1:	pushw %bx				# bh the DMA mode, bl the command
	movb $6, %al
	outb %al, $0x0A
	outb %al, $0x0C
	movb %bh, %al
	outb %al, $0x0B
	movw %es, %ax				# es:0 as page and address
	movb %ah, %bl
	movb $4, %cl
	shrb %cl, %bl
	shlw %cl, %ax
	outb %al, $4
	movb %ah, %al
	outb %al, $4
	movb %bl, %al
	outb %al, $0x81
	movb $0xFF, %al
	outb %al, $5
	movb 0x504, %al
	addb %al, %al
	decb %al
	outb %al, $5
	movb $2, %al
	outb %al, $0x0A
	movb $0, 0x500
	popw %bx
	movb %bl, %al
	call fout
	movw 0x506, %ax				# sector = 18 c + 9 h + s - 1
	movb $18, %bl
	divb %bl
	movb %al, %bh				# cylinder
	movb %ah, %al
	xorb %ah, %ah
	movb $9, %bl
	divb %bl				# al head, ah sector - 1
	movw %ax, %cx
	shlb $1, %al
	shlb $1, %al
	call fout
	movb %bh, %al
	call fout
	movb %cl, %al
	call fout
	movb %ch, %al
	incb %al
	call fout
	movb $2, %al
	call fout
	movb $9, %al
	call fout
	movb $0x2A, %al
	call fout
	movb $0xFF, %al
	call fout
	call fwait
	call fin				# ST0
	movb %al, %ah
	andb $0xC0, %ah
	movw $6, %cx
2:	call fin
	loop 2b
	orb %ah, %ah
	jz 3f
	movb $0xF0, %al
	jmp err
3:	jmp done
fwait:	xorw %cx, %cx				# until IRQ 6 has come
	movb $64, %bl
1:	cmpb $0, 0x500
	jne 2f
	loop 1b
	decb %bl
	jnz 1b
	movb $0xF6, %al
	jmp err
2:	movb $0, 0x500
	ret
fout:	pushw %ax				# a byte to the controller once it asks for one
	movw $0x3F4, %dx
1:	inb %dx, %al
	andb $0xC0, %al
	cmpb $0x80, %al
	jne 1b
	popw %ax
	incw %dx
	outb %al, %dx
	ret
fin:	movw $0x3F4, %dx
1:	inb %dx, %al
	andb $0xC0, %al
	cmpb $0xC0, %al
	jne 1b
	incw %dx
	inb %dx, %al
	ret
irq6:	pushw %ax
	movb $1, %al
	ss movb %al, 0x500
	movb $0x20, %al
	outb %al, $0x20
	popw %ax
dummy:	iret
	.align 2
table:
