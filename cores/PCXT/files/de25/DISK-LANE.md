<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# The disks over ring 1 of the OCRAM mailbox

Status: **simulated, built with "The rule" as below, timing met, tried on a board** (2026-12-31, `.rbf` with SHA-256 0bcc2cd5…; only notes under `de25/` were changed after the build).
Over the link with Main v0.9.0, and over ring 1 with a newer test version of Main, at the highest CPU speed: FreeDOS starts from a 20 MB hard disk image; files copied between floppy and hard disk are the same,
also after loading the core again; 12,800 writes and as many reads sent close to the end of another read, on each path: none lost, none on a wrong sector. An earlier build, without the rule as it is now, had failed that test.
The same step as in the Tandy1000 port, whose `de25/DISK-LANE.md` has the study, the numbers and the board's results. `ide.v`, `floppy.v`'s host side and `hps_ext.v` are the same text in both.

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

Macros: `MISTER_OCRAM_FIO`, `_FIO_GAP=4`, `_UIO`, `_FIO_SELS=13`, `_IDE`. At gap 4 a word comes every six clocks; `ide.v` moves its position one clock after a word, `floppy.v` takes one a clock.
A floppy byte must not be read twice, so floppy writes can never be captures.

**The core must work with v0.9.0 over the link as well as with a Main that knows bit 14.** Owed on a board for every build: both, with a copy of files and a compare of the images on a PC.

## The host's order

- The ring only if C_CAPS bits 1 and 14 are set and C_K[9]'s mask has selects 0 and 3; else the link, without a fault.
- The data records of one request one after the other, at most four on the ring. For a link message the ring drains first, then the block goes on. After the last sector it drains, then the task file, then the poll.
- Never a data record behind a task file without a poll that shows `101`; never a register access (F000 to F006) between two sectors of a block.
- A write is answered only when the card has it. A record that has not played for 20 ms ends the session.

## The pause

`emu` gives READY as `processor_ready && (~pause_core || ldr_hold_request)`. Before, a file chosen while F12 had paused the machine waited for ever: the CPU stood inside a bus cycle and never gave up the bus, and the link hung with it.
Now the CPU ends that one cycle, stands aside for the file, and stands still again. Only a file load in a pause behaves differently from the DE10.

**The old task file.** Its word 5 (F005) clears whatever request stands. If the guest acts between Main's poll and that word:

| guest | result |
|---|---|
| SRST | Main never sees it; the guest reads "ready" and goes on |
| a write, then a read command under BSY | status 50, no request, no data: a guest without a timeout hangs |
| a read, then a second read under BSY | the old sectors as the answer, no error |
| a read, then a write under BSY | the write is lost with a good status |


The same on the link and, by its source, on the DE10.

## The rule (MISTER_DE25 only)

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

### Who owns what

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

### What a real drive does

While BSY stands, a drive ignores writes to these registers (ATA-2 draft, rev. 4c), or the result is undefined and may abort the running command (ATA-3 and ATA-6 drafts). SRST always works.

**Why not drop the guest's command under BSY instead**, as a drive does? Here BSY also stands while Main is late or the card is slow, up to seconds, and at the start of the core until Main answers. A driver that gives up and sends its next command, or selects a drive before it looks at BSY (the XTIDE BIOS writes the drive register first), would lose that write. The DE10 has always served the newer command; the guard keeps that and only removes the old answer.

So of several commands under BSY the last one is served.

### Resets

| | in the window | result |
|---|---|---|
| SRST | after a written sector, before the poll | rule 2: the sector is fetched, then the reset is served |
| SRST | during an answer | rule 1: the answer is dropped |
| SRST, then a command before the poll | | the command is served; the host does not see the reset |
| the machine's reset | any | everything is cleared at once: a sector taken and not yet polled **is lost** (known, as before) |
| the host starts afresh | after a written sector, before the poll | its transfer state is gone: the sector **is lost** (known) |

### Checked

`tb/de25/ide_late.sh`, `ide.v` alone, against a host that keeps its own transfer state as Main does:

- the command and the poll at every distance around the last word of a sector;
- the guest's register writes and command at every clock of a read's whole answer, with 4, 23 and 60 clocks between two bus cycles;
- the drive's reset and the machine's at every clock of a read's whole answer, whose words go on arriving after it, then a write;
- 1500 random programs: registers in any order, also written behind a command, commands and resets with or without a look at BSY, transfers left half way, one to five sectors.

After each case every sector of the disk is compared: the named ones hold the new data, no other has changed. The DE10's text and eight planted faults fail. The first two clocks after a data word are not covered: no bus cycle is that short.
The whole machine: arms `race`, `gap` and `guard` of the disk bench; `gap` fails on the text before the rules, on the link and on ring 1, for a read and a write. **Not looked at:** ao486 (own `ide.v`), and fast read.

