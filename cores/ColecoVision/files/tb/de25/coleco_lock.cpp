// SPDX-License-Identifier: GPL-3.0-or-later
// Upstream's cv_console (Vup) and the DE25-Nano's copy (Va5) on the same inputs (tb/de25/coleco_lock.sh). A segment is a
// reset, then the BIOS with a random program as cartridge; every output, and the savestate registers, are compared on
// every clock. The end of a segment loads a savestate: the copy must give back what was saved, WZ in the right order.
#include "Vup.h"
#include "Va5.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <cstring>
#include <set>
#include <sys/wait.h>
#include <unistd.h>
double sc_time_stamp() { return 0; }
static Vup *u; static Va5 *a;
static uint8_t bios[8192], ram[32768], vram[16384], rom[1 << 20];
static uint64_t clk = 0, s = 88172645463325252ull;
static uint32_t rnd() { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return uint32_t(s >> 16); }
static long bad = 0, frames = 0, clashes = 0;
static std::set<uint32_t> sounds, colours;

#define IN(p, v) do { auto x_ = (v); u->p = x_; a->p = x_; } while (0)
#define SAME(p) do { if (u->p != a->p && bad++ < 4) printf("  clock %llu: %s is %x, upstream's %x\n", \
	(unsigned long long)clk, #p, unsigned(a->p), unsigned(u->p)); } while (0)

static void compare() {
	SAME(por_n_o); SAME(ctrl_p5_o); SAME(ctrl_p8_o); SAME(bios_rom_a_o); SAME(bios_rom_ce_n_o); SAME(cpu_ram_a_o);
	SAME(cpu_ram_ce_n_o); SAME(cpu_ram_rd_n_o); SAME(cpu_ram_we_n_o); SAME(cpu_ram_d_o); SAME(vram_a_o); SAME(vram_we_o);
	SAME(vram_d_o); SAME(cart_a_o); SAME(cart_en_80_n_o); SAME(cart_en_a0_n_o); SAME(cart_en_c0_n_o); SAME(cart_en_e0_n_o);
	SAME(cart_rd); SAME(cart_en_sg1000_n_o); SAME(col_o); SAME(rgb_r_o); SAME(rgb_g_o); SAME(rgb_b_o); SAME(hsync_n_o);
	SAME(vsync_n_o); SAME(blank_n_o); SAME(hblank_o); SAME(vblank_o); SAME(comp_sync_n_o); SAME(ss_d_o); SAME(ss_bnd_o);
	SAME(audio_o);
}
static void tick(bool cmp = true) {
	// the block RAMs and the cartridge answer one clock after the address, the write goes in at the same edge
	uint8_t b = bios[u->bios_rom_a_o & 8191], c = rom[u->cart_a_o & 0xfffff];
	bool rw = u->clk_en_10m7_i && !u->cpu_ram_we_n_o && !u->cpu_ram_ce_n_o, vw = u->vram_we_o;
	if (rw) ram[u->cpu_ram_a_o & 32767] = u->cpu_ram_d_o;
	if (vw) vram[u->vram_a_o & 16383] = u->vram_d_o;
	uint8_t r = ram[u->cpu_ram_a_o & 32767], v = vram[u->vram_a_o & 16383];
	clashes += rw + vw;
	static int vs = 1; if (vs && !u->vsync_n_o) frames++;
	vs = u->vsync_n_o;
	IN(clk_i, 1); u->eval(); a->eval();
	IN(bios_rom_d_i, b); IN(cart_d_i, c); IN(cpu_ram_d_i, r); IN(vram_d_i, v);
	// a word read while it is written: upstream's RAM gives the new data, the M20K gives anything
	if (rw) a->cpu_ram_d_i = rnd(); if (vw) a->vram_d_i = rnd();
	clk++; IN(clk_en_10m7_i, (clk & 3) == 0);
	IN(clk_i, 0); u->eval(); a->eval();
	if (cmp) compare();
	sounds.insert(u->audio_o); colours.insert(u->col_o);
}
// a cartridge of plausible Z80 text, so that a jump to anywhere lands in code that writes ports and moves data
static void program(bool sg) {
	static const uint8_t port[] = {0xbe, 0xbe, 0xbf, 0xbf, 0xff, 0xff, 0xff, 0x7f, 0x7e, 0x50, 0x51, 0x52, 0x53, 0x80, 0xc0, 0xe0, 0xfc, 0xdc, 0xdd};
	size_t i = 0;
	auto p = [&](uint8_t x) { if (i < sizeof rom) rom[i++] = x; };
	auto out = [&](uint8_t pt, uint8_t v) { p(0x3e); p(v); p(0xd3); p(pt); };
	while (i < sizeof rom) switch (rnd() % 16) {
		case 0: { uint8_t r = rnd() & 7, v = rnd(); out(0xbf, r == 1 ? v | 0x40 : v); out(0xbf, 0x80 | r); break; }     // VDP register
		case 1: out(0xbf, rnd()); out(0xbf, rnd() & 0x7f); break;                                                     // VDP address
		case 2: out(0xbe, rnd()); out(0xbe, rnd()); break;
		case 3: { uint8_t c = (rnd() & 3) << 5; out(0xff, 0x80 | c | (rnd() & 15)); out(0xff, rnd() & 63); out(0xff, 0x90 | c | (rnd() & 7)); break; }
		case 4: case 5: { uint8_t r = rnd() % 14; out(0x50, r); out(0x51, r == 7 ? rnd() & 0x3f : r > 7 && r < 11 ? rnd() & 31 : rnd()); break; }
		case 6: out(port[rnd() % sizeof port], rnd()); break;
		case 7: p(0xdb); p(port[rnd() % sizeof port]); break;
		case 8: p(0x06); p(rnd() & 7); p(0x0e); p(port[rnd() % sizeof port]); p(0xed); p(0xa0 | (rnd() & 0x1b)); break;    // B, C and a block move
		case 9: p(0xcb); p(rnd()); break;
		case 10: p(rnd() & 1 ? 0xdd : 0xfd); p(0xcb); p(rnd()); p(rnd()); break;
		case 11: p(0x21); p(rnd()); p(0x60 + rnd() % 32); break;               // LD HL into the RAM
		case 12: p(0xcb); p(0x46 | (rnd() & 0x38)); break;                     // BIT n,(HL): shows WZ
		case 13: p(0x80 | (rnd() & 0x3f)); break;
		case 14: { uint8_t o = rnd() & 0x3f; p(o == 0x10 || (o & 0x27) == 0x20 || o == 0x18 || o == 0x31 ? 0x08 : o); break; }
		default: if (rnd() % 16) { p(0xe5); p(0x23); p(0xc1); } else { p(0xc3); p(rnd()); p(0x80 | (rnd() & 0x3f)); } break;  // PUSH, POP; JP
	}
	if (!sg) for (int k = 0; k < (1 << 20); k += 0x4000) { static const uint8_t h[] = {0x55, 0xaa, 0, 0, 0, 0, 0, 0, 0, 0, 0x24, 0x80}; memcpy(rom + k, h, sizeof h); }
}
static uint8_t peek(int ad, uint8_t &up) { IN(ss_a_i, ad); u->eval(); a->eval(); up = u->ss_d_o; return a->ss_d_o; }
static bool boundary() { for (int k = 0; k < 400000; k++) { if (u->ss_bnd_o) return true; tick(); } return false; }

// upstream's text untouched: run to the clock at which the sound chip takes a write, then again from the same state
// with a reset 1 to 24 clocks before it. Upstream's CPU must never fetch again after some of them, the copy's always
static int hang() {
	int p[2], n = 0, hung = 0, dead = 0; if (pipe(p)) return 2;
	for (long k = 0; k < 3000000 + long(rnd() % 100000); k++) { IN(ss_a_i, 0xb2); tick(); }
	if (!fork()) {
		while ((u->ss_d_o & 0x60) || n < 30) { tick(); n++; }
		while (!(u->ss_d_o & 0x60)) { tick(); n++; }
		if (write(p[1], &n, sizeof n)) {} _exit(0);
	}
	wait(nullptr); if (read(p[0], &n, sizeof n) != sizeof n) return 2;
	if (bad) { printf("FAIL upstream as it is differs before any reset in a write\n"); return 1; }
	fflush(stdout);
	for (int d = 1; d <= 24; d++) {
		if (!fork()) {
			for (int k = 0; k < n - d; k++) tick();
			if (bad) _exit(4);
			IN(reset_n_i, 0); for (int k = 0; k < 2000; k++) tick(false);
			IN(reset_n_i, 1);
			long up = 0, a5 = 0;
			for (int k = 0; k < 400000; k++) { tick(false); up += u->ss_bnd_o; a5 += a->ss_bnd_o; }
			_exit(!a5 ? 2 : !up);
		}
		int st; wait(&st); st = WIFEXITED(st) ? WEXITSTATUS(st) : 3;
		if (st == 1) hung++; else if (st) dead++;
	}
	printf("%s upstream as it is: of 24 resets around a sound write, its CPU never runs again after %d; the copy fails after %d\n",
		hung && !dead ? "HUNG" : "FAIL", hung, dead);
	return !(hung && !dead);
}
int main(int argc, char **argv) {
	FILE *f = fopen(argv[1], "rb"); if (!f || fread(bios, 1, 8192, f) != 8192) return 2;
	int segs = atoi(argv[2]), loads = 0;
	u = new Vup; a = new Va5;
	IN(ss_frz_i, 0); IN(ss_wr_i, 0); IN(ss_cpuset_i, 0); IN(ss_cpu_cen_p_i, 0); IN(ss_cpu_cen_n_i, 0);
	for (int g = 0; g < segs && !bad; g++) {
		bool sg = g % 3 == 2;
		program(sg);
		IN(sg1000, sg); IN(dahjeeA_i, sg && (g & 1)); IN(border_i, g & 1);
		// the first segment has no cartridge: the BIOS's own screen
		if (g == 0 && argc < 4) memset(rom, 0xff, sizeof rom);
		IN(cart_pages_i, rnd() & 63);
		IN(reset_n_i, 0); for (int k = 0; k < 200; k++) tick(g || k > 100);
		IN(reset_n_i, 1);
		if (argc > 3) return hang();
		long len = g == 0 ? 6000000 : 1200000;
		for (long k = 0; k < len && bad < 4; k++) {
			if ((k & 1023) == 0) {
				IN(ctrl_p1_i, rnd() & 3); IN(ctrl_p2_i, rnd() & 3); IN(ctrl_p3_i, rnd() & 3); IN(ctrl_p4_i, rnd() & 3);
				IN(ctrl_p6_i, rnd() & 3); IN(joy0_i, rnd() & 255); IN(joy1_i, rnd() & 255);
				if ((k & 65535) == 0) { IN(ctrl_p7_i, rnd() & 3); IN(ctrl_p9_i, rnd() & 3); }
			}
			IN(ss_a_i, 32 + rnd() % 192);
			tick();
		}
		if (bad || !boundary()) continue;
		// save, run on, load
		uint8_t save[256], x, y;
		IN(ss_frz_i, 1); tick();
		for (int k = 32; k < 224; k++) { save[k] = peek(k, y); if (save[k] != y) { bad++; printf("  register %d differs at a save\n", k); } }
		IN(ss_frz_i, 0); for (int k = 0; k < 50000; k++) tick();
		if (!boundary()) continue;
		IN(ss_frz_i, 1); tick();
		for (int k = 32; k < 224; k++) { IN(ss_a_i, k); IN(ss_d_i, save[k]); IN(ss_wr_i, 1); tick(false); }
		IN(ss_wr_i, 0); IN(ss_cpuset_i, 1); for (int k = 0; k < 5; k++) tick(false);
		IN(ss_cpuset_i, 0); tick(false);
		for (int k = 32; k < 62; k++) {
			x = peek(k, y);
			int w = k == 59 ? 60 : k == 60 ? 59 : k;   // upstream swaps WZ's bytes
			if (x != save[k]) { bad++; printf("  register %d is %02x after a load, saved %02x\n", k, x, save[k]); }
			if (y != save[w]) { bad++; printf("  upstream's register %d is %02x after a load, saved %02x\n", k, y, save[w]); }
		}
		loads++; IN(ss_frz_i, 0);
	}
	bool full = frames > 20 && sounds.size() > 500 && colours.size() == 16 && loads > segs / 2;
	printf("%s %d segments, %llu clocks, %ld frames, %zu sound levels, %zu colours, %d savestate loads, %ld RAM writes, %ld differences\n",
		bad || !full ? "FAIL" : "PASS", segs, (unsigned long long)clk, frames, sounds.size(), colours.size(), loads, clashes, bad);
	return bad || !full;
}
