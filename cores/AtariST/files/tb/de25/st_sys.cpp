// SPDX-License-Identifier: GPL-3.0-or-later
// st_sys.sh's board and Main: the clocks, the SDRAM chip (its function: st_sdram_model.sv checks its timing), the serial link's
// commands for status, keys, the TOS download (one word a strobe, the next only after GAP clocks with io_wait low, as
// sys/lw_lane.sv's lw_link_seq) and the floppy, and a log of the core's pins and buses, clk_32 by clk_32.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>
#include <vector>
static Vtb *t; static uint64_t n96 = 0, e32 = 0; static std::vector<uint16_t> ram(1 << 24, 0);
static long reads = 0, writes = 0, refs = 0, bad_cmd = 0; static int bad = 0;
static uint64_t opt(const char *k, uint64_t d) { const char *m = Verilated::commandArgsPlusMatch(k); return *m ? strtoull(m + strlen(k) + 2, 0, 0) : d; }
static bool lock_; static FILE *lg; static uint64_t dump0 = 0, dump1 = 0;

// ---- the chip: CL 2, bursts of 4, single writes. A command registered at clk_96 edge n is taken half a clock later, and its
// data are sampled by the core at edge n+3 (de25/NOTES.md, "SDRAM")
struct Rd { uint64_t at; uint16_t v; }; static std::deque<Rd> q; static int row[4]; static bool open_[4];
static void chip() {
	int c = t->sd_c & 7, dqm = (t->sd_c >> 3) & 3, ba = (t->sd_c >> 5) & 3, a = t->sd_a;      // {BA, DQMH, DQML, RAS, CAS, WE}
	if (c == 3) { if (open_[ba]) bad_cmd++; row[ba] = a; open_[ba] = true; }
	else if (c == 5 || c == 4) {
		if (!open_[ba]) bad_cmd++;
		int col = a & 511; uint32_t base = (ba << 22) | (row[ba] << 9);
		if (c == 5) { reads++; for (int i = 0; i < 4; i++) q.push_back({n96 + 2 + i, ram[(base | (col & ~3) | ((col + i) & 3)) & 0xFFFFFF]}); }
		else { writes++; uint16_t &m = ram[(base | col) & 0xFFFFFF], d = t->sd_do;
			if (!(dqm & 1)) m = (m & 0xFF00) | (d & 0xFF); if (!(dqm & 2)) m = (m & 0xFF) | (d & 0xFF00); }
		if (a & 1024) open_[ba] = false;
	}
	else if (c == 1) { refs++; for (int i = 0; i < 4; i++) if (open_[i]) bad_cmd++; }
	else if (c == 2) for (int i = 0; i < 4; i++) open_[i] = false;
}
static uint32_t at(uint32_t w) { return ((w >> 20 & 3) << 22) | ((w >> 8 & 0xFFF) << 9) | ((w >> 22 & 1) << 8) | (w & 0xFF); } // the controller's map
static uint32_t peek32(uint32_t b) { return ram[at(b >> 1)] << 16 | ram[at((b >> 1) + 1)]; }

// ---- one clk_32: three clk_96
static uint64_t h[4], last[4]; static long lines = 0; static int phs = 1; static std::vector<long> ref_ln;
static long ref_mark = 0; static uint64_t ms_mark = 0; static long ms_ref = 0, ms_min = 1 << 30; static long busy_slots = 0;
static void mix(uint64_t &x, uint64_t v) { x = (x ^ v) * 0x100000001B3ull; x ^= x >> 29; }
static void tick() {
	for (int k = 0; k < 3; k++) {
		if (n96) chip();
		while (!q.empty() && q.front().at < n96) q.pop_front();
		t->sd_den = !q.empty() && q.front().at == n96; t->sd_di = t->sd_den ? q.front().v : 0;
		t->c96 = 1;
		if (k == 0) { t->c32 = 1; int p = e32 & 15; if (p == 1) t->c2 = 1; if (p == 9) t->c2 = 0; }
		t->caud = (n96 % 4) < 2; t->c50 = n96 & 1;
		t->eval();
		t->c96 = 0; if (k == 1) t->c32 = 0; t->eval();   // clk_32 falls after 3 of its 6 halves
		 n96++;
	}
	e32++;
	if (lock_ && e32 > dump0 - 1 && e32 < dump1) fprintf(lg, "%llu a %06x ctl %02x dt %d do %04x di %04x vid %07x aud %08x misc %02x bc %d ram %06x req %d\n",
		(unsigned long long)e32, t->w_a << 1, t->w_ctl, t->w_dtk, t->w_do, t->w_di, t->w_vid, t->w_aud, t->w_misc, t->w_bc, t->w_ram_a << 1, t->w_req);
	mix(h[0], ((uint64_t)t->w_a << 24) | (t->w_ctl << 17) | (t->w_dtk << 16) | t->w_do); // read data as the bus cycle ends: before that the DE10-Nano's text also latches the idle pins after a WRITE
	{ static int c = 0; static uint16_t d = 0; if (!(c & 32) && (c & 16) && (t->w_ctl & 32)) mix(h[1], d); c = t->w_ctl; d = t->w_di; }
	
	mix(h[2], t->w_vid); mix(h[3], ((uint64_t)t->w_misc << 32) | t->w_aud);
	if (!t->w_hs && phs) { lines++; ref_ln.push_back(refs - ref_mark); ref_mark = refs; }
	phs = t->w_hs;
	if (e32 - ms_mark == 32085) { long r = refs - ms_ref; if (ms_mark && r < ms_min) ms_min = r; ms_ref = refs; ms_mark = e32; }
	if (lock_ && !(e32 & 32767)) fprintf(lg, "H %llu bus %016llx din %016llx vid %016llx misc %016llx\n", (unsigned long long)e32,
		(unsigned long long)h[0], (unsigned long long)h[1], (unsigned long long)h[2], (unsigned long long)h[3]);
}
static void run(uint64_t n) { while (n--) tick(); }
static void until(uint64_t e) { if (e32 > e) { printf("BAD the script is late: %llu > %llu\n", (unsigned long long)e32, (unsigned long long)e); bad++; } while (e32 < e) tick(); }
// ---- the link
static int GAP = 60; static long stalls = 0;
static uint16_t word(uint16_t d, int gap, bool wait_) {
	t->h_din = d; t->h_stb = 1; tick(); t->h_stb = 0;
	for (int c = 0; c < gap;) { bool w = t->h_wait; tick(); if (wait_ && w) { c = 0; stalls++; } else c++; }
	return t->h_dout;
}
static void uio(std::vector<uint16_t> v) { t->h_uio = 1; run(3); for (auto x : v) word(x, 20, false); t->h_uio = 0; run(8); }
static void fp(std::vector<uint16_t> v) { t->h_fp = 1; run(3); for (auto x : v) word(x, 20, false); t->h_fp = 0; run(8); }
static std::vector<uint16_t> image(1440 * 256); static long fr = 0, fw = 0; static bool floppy;
static void serve() {                                             // Main's poll, at fixed times
	t->h_uio = 1; run(3); uint16_t s = word(0x16, 20, false); word(0, 20, false); uint32_t l = word(0, 20, false); l |= (uint32_t)word(0, 20, false) << 16;
	t->h_uio = 0; run(8);
	int rd = s & 1, wr = s >> 1 & 1, d = s >> 2 & 15, cnt = (s >> 9 & 63) + 1; if (!(rd | wr)) return;
	if (l + cnt > 1440) { printf("BAD floppy LBA %08x\n", l); bad++; l = 0; }
	t->h_uio = 1; run(3); word((wr ? 0x18 : 0x17) | d << 8, 20, false);
	for (int i = 0; i < cnt * 256; i++) if (rd) word(image[l * 256 + i], 12, false); else image[l * 256 + i] = word(0, 12, false);
	t->h_uio = 0; run(20); (rd ? fr : fw)++;
}
int main(int argc, char **argv) {
	Verilated::commandArgs(argc, argv); t = new Vtb;
	std::vector<uint16_t> rom; { const char *m = Verilated::commandArgsPlusMatch("ROM"); FILE *f = fopen(m + 5, "rb"); int a, b;
		if (!f) { printf("BAD no ROM\nFAIL\n"); return 1; } while ((a = fgetc(f)) >= 0 && (b = fgetc(f)) >= 0) rom.push_back(a | b << 8); fclose(f); }
	GAP = opt("GAP", 60); lock_ = opt("LOCK", 0); uint64_t N = opt("N", 6000000), st = opt("STATUS", 6); floppy = opt("FLOPPY", 0);
	dump0 = opt("DUMP", 1ull << 62); dump1 = dump0 + 32768; bool hog = opt("HOG", 0);
	if (lock_) lg = fopen(Verilated::commandArgsPlusMatch("OUT") + 5, "w");
	for (size_t i = 0; i < image.size(); i++) image[i] = i * 40503 ^ i >> 7;
	t->c96 = t->c32 = t->c2 = 0; t->eval();                         // or the first edge is not one: clocks start low
	t->rst = 1; until(50);
#ifndef DE25
	run(2);                                                       // the DE25-Nano's init has two flops
#endif
	t->rst = 0; until(100);
	uio({0x1E, (uint16_t)(st | 1), (uint16_t)(st >> 16), 0, 0}); until(12000);
	if (!t->w_rdy) { printf("BAD the SDRAM is not ready 374 us after the reset\n"); bad++; }
	if (floppy) { uio({0x1D, 0x4000, 0x000B, 0, 0}); uio({0x1C, 1}); }
	uint64_t t0 = e32;
	fp({0x55, 0}); fp({0x53, 1}); t->h_fp = 1; run(3); word(0x54, 20, false);
	for (size_t i = 0; i < rom.size(); i++) { bool end = !lock_ && i + 1 == rom.size(); word(rom[i], end ? 1 : GAP, !lock_ && !end); }
	if (lock_) { t->h_fp = 0; run(2); fp({0x53, 0}); }
	else { t->h_fp = 0; tick(); t->h_fp = 1; tick(); word(0x53, 1, false); word(0, 1, false); t->h_fp = 0; run(8); }  // the end at once: the last word is still on its way
	run(4000); int dl = 0; for (size_t i = 0; i < rom.size(); i++) { uint16_t v = ram[at((0xE00000 >> 1) + i)]; if (v != (uint16_t)(rom[i] << 8 | rom[i] >> 8)) dl++; }
	printf("download: %zu words, GAP %d, %.1f clk_32 a word, %ld clocks held by ioctl_wait, wrong in the SDRAM %d\n", rom.size(), GAP, (double)(e32 - t0) / rom.size(), stalls, dl);
	if (dl) bad++;
	if (lock_) until(1000000);
	uio({0x1E, (uint16_t)st, (uint16_t)(st >> 16), 0, 0});
	uint64_t s0 = e32; int k = 0;
	while (e32 - s0 < N) {
		run(9000); if (floppy) serve();
		if (++k % 40 == 5) uio({0x05, (uint16_t)(0x1C + k % 7)}); if (k % 40 == 15) uio({0x05, 0xF0, (uint16_t)(0x1C + (k - 10) % 7)});
		if (k % 40 == 25) uio({0x04, 0x09, 5, 3});
		if (k == 60) { ref_ln.clear(); ms_mark = 0; ms_min = 1 << 30; ms_ref = refs; ms_mark = e32; }
	}
	long lo = 1 << 30, sum = 0; for (size_t i = 0; i + 8 <= ref_ln.size(); i++) { long s = 0; for (int j = 0; j < 8; j++) s += ref_ln[i + j]; if (s < lo) lo = s; }
	for (auto x : ref_ln) sum += x;
	uint32_t loops = peek32(0x7F00), err = peek32(0x7F04), sumv = peek32(0x7F08);
	printf("ran %.1f ms: loops %u, errors %u, checksum %08x; SDRAM reads %ld writes %ld refreshes %ld, illegal commands %ld; turbo bus %d; disk reads %ld writes %ld\n",
		N / 32085.0, loops, err, sumv, reads, writes, refs, bad_cmd, t->w_turbo, fr, fw);
	printf("refresh: %.1f a line, the poorest 8 lines %ld, the poorest millisecond %ld (128 needed)\n", ref_ln.empty() ? 0.0 : (double)sum / ref_ln.size(), lo, ms_min);
	if (loops < (floppy ? 2u : 3u) || (!hog && err) || bad_cmd || ms_min < 128) bad++;
	if (floppy) { uint16_t v = image[8 * 256]; if (fr < 2 || fw < 2 || !v || (v >> 8 | (v & 255) << 8) > loops + 1) { printf("BAD the disk: sector 9 begins %04x\n", v); bad++; } }
	if (lg) fclose(lg);
	printf(bad ? "FAIL\n" : "PASS\n"); t->final(); return 0;
}
