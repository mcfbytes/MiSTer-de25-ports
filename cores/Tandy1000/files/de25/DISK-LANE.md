<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# The disks over ring 1 of the OCRAM mailbox

Status: **simulated, built with "The rule" as below, timing met, tried on a board** (2026-12-31, `.rbf` with SHA-256 a1586e2d…; only notes were changed after the build).
Over the link with Main v0.9.0, and over ring 1 with a newer test version of Main, at the highest CPU speed, with one disk size and one DOS: FreeDOS starts from a 20 MB hard disk image; files copied between
floppy and hard disk and on the hard disk are the same, also after loading the core again; 12,800 writes and 12,800 reads sent close to the end of another read, on each path: none lost, none on a wrong sector.
"Measured" and the studies below are of an earlier build, without the rule.

First step: records towards the core. No captures (C_CAPS bit 12 is 0), so every read from the controllers stays on the link.

## What goes where

| Message | Carrier with a Main that knows C_CAPS bit 14 | With any other Main |
|---|---|---|
| hard disk sector to the guest (`0x61`, F0FF), 259 words | ring 1, one record | link |
| task file and drive registers (`0x61`, F000 to F006) | ring 1 | link |
| floppy sector to the guest (`0x61`, F2FF), one byte a word | ring 1, two records of 259 words | link |
| floppy media registers, clock chip (`0x61`, F200, F280, F400) | ring 1 where Main's disk code sends them, else link | link |
| the poll (`0x63`), task file and floppy parameters read (`0x62`) | link | link |
| sectors the guest writes, hard disk and floppy (`0x62`) | link | link |
| files (select 1) | link: the mask has no select 1 | link |
| menu rows (selects 2, 3) and picture messages (select 0) | ring 1, **also with an older Main that knows the lane** | ring 1 or link |

Macros: `MISTER_OCRAM_FIO`, `_FIO_GAP=4`, `_UIO`, `_FIO_SELS=13`, `_IDE`. No new module and no change to `floppy.v`; `hps_ext.v` and `ide.v` carry the guard only ("The guard"): at gap 4 a word comes every six clocks,
`ide.v` moves its position one clock after a word, `floppy.v` takes one a clock. A floppy byte must not be read twice, so floppy writes can never be captures.

## The order rules the bench's host keeps (Main's design for bit 14)

1. The ring only if C_CAPS bits 1 and 14 are set and C_K[9]'s mask has selects 0 and 3; else the link, without a fault.
2. One record at a time: before the next record, poll or link word, C_IDX[1] has reached the head. So no poll sees a request that a record on its way will end.
3. A read: the sectors, then the task file, both on the ring. 512 bytes a record. No register access between two sectors of a block.
4. A write is answered only when the card has it. Up to 300 ms may pass between the guest's last byte and the task file. BSY stands meanwhile, no record is under way, and menu and picture messages go on.
5. A record that has not played for 20 ms ends the session. Main then leaves the core. It does not go on over the link.

**Guessed** (Main was read, not run): the pause between polls, the clocks a link word takes (140, from 2.8 us), the time of one RAM access (200 ns; also 40 and 600), the mix of menu and picture
messages, that status is sent as a record, and the whole `AFTER=repair` arm: a host that goes on over the link in the same session.

**Going on in the same session is not safe, which is why rule 5 is right.** A cut data record can be repeated (one register read, then the whole block). A cut task file can be repeated as long as
its sixth word was not strobed. If it was, the guest is free and may have asked again, and the host cannot tell the two requests apart. In a floppy sector nothing can be repeated: the FIFO keeps the bytes.

**Not covered:** a reset of the drive while a write waits its 300 ms, a guest that gives up before that (real BIOS timeouts were not read), the keyboard's answers to its reset. In simulation the disks
also work with a player gap of 2 and of 1; 4 is kept as the margin.

## The pause

`emu` gives READY as `processor_ready && (~pause_core || bios_access_request)`. Before, a file chosen while F12 had paused the machine waited for ever, because the CPU stood inside a bus cycle and
never gave up the bus, and the link hung with it. Now the CPU ends that one cycle, stands aside for the file, and stands still again. Only a file load in a pause behaves differently from the DE10.

## Board test

Images, scripts and the link's results: the hard disk test of 2026-12-30 (`board/run.sh`, `board/all.sh`, `PLAN.md` there). **Never read or write the mailbox by hand (`devmem`).**
Mains: N = the first that knows bit 14; O = v0.9.0.

1. **First load, N.** Note every line of Main with `OCRAM`. Bad: `no IDE frames (REASON)`, `declares no IDE frames`. The menu must open and move, the picture must come: both use ring 1 now for the first time in this core.
2. `all.sh` whole, at 4.77 MHz and at the fastest setting: F, T, V, X pass, `IMAGE CHECK PASSED 71 files right`.
3. **Is the ring in use?** The diag file's `car` record: `r1bus` rises, `lnbus` rises only with guest writes and polls' reads. With O: `r1bus` is absent or 0.
4. **What a record costs Main:** `wrbus` / `r1bus` (T-RT's time to store one, 131 words) and `plbus` / `r1bus` (until it has played, seen once a round). Nobody has measured these.
5. **Menu and picture beside a running copy:** in test T open the menu, walk through every page, change the CPU speed and the scan doubler, close it, 20 times. T must still say SAME. No line `lane_stalled` or an end of the session.
6. **Reset in a copy** from the menu, ten times, then V. **The menu core and back** in a copy, then `chkdsk`-like image check with `run.sh get`.
7. **The pause:** F12, then "EC00 BIOS" from the menu with the same ROM, F12: the machine goes on where it stood. On the released core this hangs.
8. `all.sh` once with O: nothing may be worse than on 2026-12-30.

### What the numbers should become

Measured: v0.9.0 over the link, 2026-12-30. Simulated: `tb/de25/tandy_disk.sh same`, 16 sectors in one read, link words at 2.8 us. Expected: the measured time a sector less the simulated gain. Computed, not measured.

| | 4.77 MHz | fastest setting |
|---|---|---|
| measured, sequential read over the link | 78 KB/s (6.4 ms a sector) | 162 KB/s (3.1 ms) |
| simulated, a sector over the link, over the ring | 5.98 ms, 5.27 ms | 3.04 ms, 2.33 ms |
| **expected, sequential read over the ring** | **about 87 KB/s** | **about 205 KB/s** |
| simulated, 16 sectors written | 109.8 ms, 108.5 ms | 55.5 ms, 55.2 ms |
| simulated, one floppy sector read by DMA | 3.6 ms, 2.1 ms | 2.1 ms, 0.8 ms |

- These are upper bounds: the time Main's thread needs to store 131 words in uncached RAM is not in them (step 4).
- Below 80 and 170 KB/s the ring is not used, or Main waits for something: look at step 3 first.
- Writes, and so the copy of test T, should not change by more than a few percent.
- A real floppy sector takes longer than this: the simulation has no FreeDOS and no motor wait of a BIOS.

### Measured, 2026-12-30

The build of 3fa87b1 on the DE25-Nano, FreeDOS 1.4 from the hard disk. The estimates above were wrong for the reads.

| | v0.9.0, link | test Main, ring |
|---|---|---|
| sequential read, 4.77 MHz | 78, 78, 78 KB/s (474, 473, 473 ticks) | 78, 78, 78 KB/s (474, 474, 473 ticks) |
| sequential read, fastest | 162 KB/s, three times (230 ticks) | 162 KB/s, all 230 ticks |
| eight rounds of copy and compare, 4.77 MHz | 486.3 s, all the same | 485.5 s, all the same |
| image check | 71 files right | 71 files right, three times |

- Three reads of 2 MB at 4.77 MHz: 13,539 records on the ring, 28 link acts. Main needs 20.5 us to store a record and sees it played 0.96 ms later, in its next round.
- Why no gain: Main does one disk act a round, and a round is 1 ms (its notes). The link's 0.8 ms fitted into the same round. Only more acts a round, or sectors in one record, would show in the guest.
- **Later that day, a test Main with up to four sectors on the ring** (the order in the study below), same build:

| sequential read | 4.77 MHz | fastest |
|---|---|---|
| that Main, released core, link | 85 KB/s | 193 KB/s |
| that Main, this core, ring | 91 KB/s | 225 to 227 KB/s |

  Right with it: floppy read and write, eight rounds of copy and compare before and after five resets in a read, 71 files in the images. 14 letters typed in a long read all came, in order; pad presses and the open menu cost the read nothing. No session ended by itself. `iowmax` of Main's diag file does not time these disks and says nothing here.
- Beside a copy: a ROM loaded in a pause (no hang, the copy went on), the menu about 20 times, five resets of the machine, one return to the menu core. No session ended early.
- Not covered: this Main draws its menu itself, so rows through ring 1 were hardly used; the paused load was not tried on the released core.

## Study: request as an event

2026-12-30, only read: nothing built or simulated. **Advice: not now. Main's own change gets most of the gain without new fabric.**

**1. What rises** (levels in `ide.v` and `floppy.v`):

| | request | Main needs |
|---|---|---|
| IDE command, read or write | `100` at the write of register 7, also over an open request (then no edge) | poll word, F000 to F005 |
| IDE next block | `101`: read block consumed, or write block full | nothing new; for a write the block |
| IDE reset | `110`: power-up or SRST | poll word |
| floppy read, write, format | bit 6 or 7 for each sector; falls by itself when the FIFO is full or empty. A format looks like a write | F200; for a write or format 512 bytes |

One EVT record holds all of it: header with a tag, poll word and F200, three words of task file. Trigger on the guest's write or `io_done`, not on an edge of the level.

**2. Order and loss.**

- **Reset, abort, second command:** an old closing task file in ring 1 clears the new request (simulated later, see "Study: several records": a reset does not hang the guest, a second command under BSY can). The link has this race too, and several records in one round make it shorter, not longer. So: a tag per event, the same tag in the frames (LFRAME has the field, today 0), and the player drops old ones. The floppy needs it too.
- **Repeat:** Main drops a tag it knows. A data request served twice sends the next block, or aborts a write.
- **Media change:** its registers go in order on ring 1, after the open answer. **Pause:** no effect.
- **EVT ring full:** the record waits; the newest request wins.
- **Lost event:** the level stays, so keep `0x63` every 50 to 100 ms as a safety net while no answer is open. A new session posts a standing request again.

**3. Writes.** 512 bytes a sector, up to 16 sectors a block. IDE can use captures (C_CAPS bit 12): the reply comes on the EVT ring. The floppy cannot, because reading its FIFO removes the bytes: it stays on the link. The guest waits until the closing task file, after the card has the data, at times 20 to 300 ms. So a faster path gains little.

**4. Cost (guess, no fit):** 250 to 400 ALMs, no M20K; captures extra. (PET2001's kind of lane: 602 and 674 measured in two cores.)

- **Reused as it is:** `ocram_evt_wr.sv` (one source more), `ocram_xing.sv`, the bell, ring 1; its player needs the tag test. PET2001's `de25_disk*.sv` serve `sd_*` slots on ring 4: a pattern only.
- **Announced by** a new C_CAPS bit (15 is free), and posted only after Main sets a new bind bit. An older Main never does, so `0x63`, the link and ring 1 work as now.
- **Cores:** `ide.v` is the same file in Tandy1000, PCXT and PCXT-EGA, `hps_ext.v` also in PCjr; `floppy.v` differs. ao486 has its own `ide.v` and `hps_ext.v`, and its fast read needs a check of its own.

**5. Speed (ESTIMATE).** Measured: 6.36 and 3.08 ms a sector, about 9.8 sectors a block. Today, from Main's code: a block of n sectors takes n + 3 rounds of 1 ms, on link and ring alike = 12.8 ms, 1.31 a sector. Left for the guest, waits for the card included: 5.05 and 1.77 ms.

| | Main, ms a block | 4.77 MHz | fastest |
|---|---|---|---|
| today, measured | 12.8 | 78 KB/s | 162 KB/s |
| Main alone, several records a round | 2 to 6 | 88 to 95 | 210 to 253 |
| event as well | 1 to 1.5 | 96 to 97 | 260 to 267 |
| no time at all | 0 | 99 | 282 |

Example: 0.5 KB / (5.05 + 3 / 9.8) ms = 93 KB/s. Then the guest's CPU and BIOS limit a read, the SD card a write. The IDE model adds no seek time.

**6. Advice.** Main first: several data records and the closing task file into ring 1 in one round (it holds 7 sectors; 16 need three fills). No new core is needed, and every core with bit 14 gains. The event adds 2 to 10 % at 4.77 MHz and 3 to 27 % at the fastest, plus Main's time for polls, and needs the tags. The race of point 2 is as old as the link; its repair is under "Study: several records".

## Study: several records of a block at once, and the old task file

2026-12-30, simulated with 3fa87b1's sources (`tb/de25/tandy_disk.sh stack race`), core unchanged.

**Main's order:** the data records of one request one after the other, at most four on the ring; for a link message (keyboard, mouse) the ring drains first, then the block goes on; after the last sector the ring drains, then the task file, then the poll. The core takes it: `ide.v` appends sectors by itself (buffer 16 KB = 32 sectors, Main refuses more) and the guest cannot read before the task file.

**Never** a data record behind any task file without a poll that shows `101`: position 0 again, over data the guest still reads (planted fault, caught). **Never** a register access (F000 to F006) between two sectors. Ring 1 has 1,024 words, a sector takes 131: seven fit.

**The old task file.** Its word 5 (F005) clears whatever request stands. If the guest acts between Main's poll and that word:

| guest | result |
|---|---|
| SRST | Main never sees it; the guest reads "ready" and goes on |
| a write, then a read command under BSY | status 50, no request, no data: a guest without a timeout hangs |
| a read, then a second read under BSY | the old sectors as the answer, no error |
| a read, then a write under BSY | the write is lost with a good status |

The same on the link and, by its source, on the DE10. The XTIDE BIOS (current source read, not the ROM here) never writes a command under BSY and waits 14 s for data. Letting the records play first does not help. Reading the request again before the task file helps only for what came before that read.

**On the board** (v0.9.0, released core, 4.77 MHz): a DOS program of ours sends the second command or the reset 0 to 32 ms after the first, on an empty scratch image. Wrong of 64 delays: read then read 37, read then write 38, write then read 13, read then reset 38. An ATA drive ignores a command under BSY, so such a program fails there too.

### The rule (MISTER_DE25 only)

The guest and the host write the same registers of `ide.v`, with nothing between them but BSY. A guest that waits for BSY is safe. One that does not has these windows; three were found on the board, one after the other:

| window | what happened |
|---|---|
| the old answer after the new command | the new command is cancelled: old data, a lost write, a hang |
| the new command before the host's poll of a written sector (request 101) | the sector is lost, without an error |
| a register written behind a command, before the host has read it | the command runs with the changed address (found in the bench) |
| the old answer between the guest's register writes and its command | the command runs with the old address: **a write lands on the last sector of the read before it**, without an error |

One more came from the text and the bench: the command in the very clock of the answer's last word.

**Three rules close the class:**

1. **An answer counts only for the request the host has polled and then read.** From a command or a reset until the poll and the read of F005 (`newer`, `polled`), and in the clock of the command, writes to F000 to F005 are dropped. F006 (presence) and F0FF (data) pass.
2. **A sector the drive has taken is fetched first.** While 101 stands unpolled (`keep`), a command or the drive's reset waits for that poll (`late_cmd`, `late_rst`); BSY stands.
3. **The guest's registers are kept apart** (`g_*`, `own`) **until its next command takes them over.** An answer cannot change them, and under BSY they do not change what the host reads.

The host needs no request number: only one request is open at a time, and the poll with the read of F005 names it. **This relies on the host:** it must not poll while words of an older answer still stand on ring 1. Main polls, and sends any act over the link, only when ring 1's consumed index has reached its head.

- The index means that `ide.v` has the word: `hps_ext.v` takes it one clock after the strobe, `ide.v` one clock later, and the player reports it at the fourth clock at the earliest (`lw_link_seq`, `GAP` 4). Only then is the index stored.
- A host that breaks this order on purpose (`+BREAK` in the bench, one answer in four) does harm: sectors lost and other sectors overwritten, in every one of 100 random programs. It is not a mere retry.
- Only a Main that is started again beside a running core rests on time: the four records that may stand take at most 0.76 ms, a start takes far longer, unless the core holds the words back all that time.

#### Who owns what

| register | guest writes | host writes | owner by state | now |
|---|---|---|---|---|
| features | port 1 | never | the guest | rule 3 for the host's view |
| sector count, sector, cylinder, drive | ports 2 to 6 | F001 to F005 | the guest, idle or with DRQ; the drive under BSY | rule 3, answers by rule 1 |
| command | port 7 | never | the guest | the latest is served |
| status, error | never (status by a command or the last data word) | F000, F005 | the drive | rule 1 |
| request | by a command, a reset, the last data word | F005 clears it | the core | rules 1 and 2 |
| block size, data position | the position, by data words | F000, F005 | the drive under BSY, the guest with DRQ | rule 1 |
| sector buffer | data port with DRQ | F0FF | the guest with DRQ, else the drive | old records may still come in: harmless, the position is 0 again at the host's read of F000 |
| interrupt, `io_wait` | reading or writing port 7 | F005 | the drive | rule 1 |
| presence | never | F006 | the host | passes always |

#### What a real drive does

While BSY stands, a drive ignores writes to these registers (ATA-2 draft, rev. 4c), or the result is undefined and may abort the running command (ATA-3 and ATA-6 drafts). SRST always works.

**Why not drop the guest's command under BSY instead**, as a drive does? Here BSY also stands while Main is late or the card is slow, up to seconds, and at the start of the core until Main answers. A driver that gives up and sends its next command, or selects a drive before it looks at BSY (the XTIDE BIOS writes the drive register first), would lose that write. The DE10 has always served the newer command; the guard keeps that and only removes the old answer.

So of several commands under BSY the last one is served.

#### Resets

| | in the window | result |
|---|---|---|
| SRST | after a written sector, before the poll | rule 2: the sector is fetched, then the reset is served |
| SRST | during an answer | rule 1: the answer is dropped |
| SRST, then a command before the poll | | the command is served; the host does not see the reset |
| the machine's reset | any | everything is cleared at once: a sector taken and not yet polled **is lost** (known, as before) |
| the host starts afresh | after a written sector, before the poll | its transfer state is gone: the sector **is lost** (known) |

#### Checked

`tb/de25/ide_late.sh`, `ide.v` alone, against a host that keeps its own transfer state as Main does:

- the command and the poll at every distance around the last word of a sector;
- the guest's register writes and command at every clock of a read's whole answer, with 4, 23 and 60 clocks between two bus cycles;
- the drive's reset and the machine's at every clock of a read's whole answer, whose words go on arriving after it, then a write;
- 1500 random programs: registers in any order, also written behind a command, commands and resets with or without a look at BSY, transfers left half way, one to five sectors.

After each case every sector of the disk is compared: the named ones hold the new data, no other has changed. The DE10's text and eight planted faults fail. The first two clocks after a data word are not covered: no bus cycle is that short.
The whole machine: arms `race`, `gap` and `guard` of the disk bench; `gap` fails on the text before the rules, on the link and on ring 1, for a read and a write. **Not looked at:** ao486 (own `ide.v`), and fast read.
