// SPDX-License-Identifier: GPL-3.0-or-later
// av_sim.sh's driver: loads a test cartridge made here, runs the machine from power-on, holds the raster to the
// numbers of de25/NOTES.md, and writes one line a video frame (hash of every output, lit pixels) for the comparisons.
#include "Vav_sim_tb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <initializer_list>
#include <string>
#include <vector>
static uint8_t cart[4096];
static void put(int at, std::initializer_list<int> l) { for (int x : l) cart[at++] = (uint8_t)x; }
// The program is this project's own. BIOS entries used: 003 draws RAM banks 1-3 for one mirror turn, 01B sends sound R1.
static void make_cart() {
	uint32_t s = 0x1234567;
	for (int i = 0; i < 4096; i++) { s = s * 1103515245u + 12345u; cart[i] = s >> 16; }
	for (int p = 0x900; p < 0x1000; p += 0x100) put(p + 0xFD, {0xA3, 0x83});            // MOVP A,@A ; RET
	put(0x000, {0xF5, 0x04, 0x00});     // P1 is all ones after a reset, which selects the cartridge at 0 too: SEL MB1 ; JMP 800
	put(0x800, {0x04, 0x10, 0x83, 0x83, 0x83, 0x83, 0x83, 0x83, 0x83, 0x83, 0x83, 0x83, 0x83, 0x83, 0x83, 0x83});
	put(0x810, {0xB9, 0x03,             // MOV R1,#3        fill banks 3..1
		0xF9, 0x39, 0xB8, 0x00,         // 812 MOV A,R1 ; OUTL P1,A ; MOV R0,#0
		0xF8, 0xE7, 0x69, 0xD8, 0x90,   // 816 MOV A,R0 ; RL A ; ADD A,R1 ; XRL A,R0 ; MOVX @R0,A
		0xE8, 0x16,                     // DJNZ R0,816
		0xE9, 0x12,                     // DJNZ R1,812
		0xBF, 0x00,                     // 81F MOV R7,#0
		0x04, 0x30});
	put(0x830, {0xE5, 0x14, 0x03, 0xF5, // 830 SEL MB0 ; CALL 003 ; SEL MB1
		0xC5, 0x1F,                     // SEL RB0 ; INC R7
		0x23, 0xF8, 0x39, 0x09, 0xAE,   // 836 MOV A,#F8 ; OUTL P1,A ; IN A,P1 ; MOV R6,A
		0x23, 0x01, 0x39,               // MOV A,#1 ; OUTL P1,A
		0xB8, 0x06, 0xFE, 0x90,         // MOV R0,#6 ; MOV A,R6 ; MOVX @R0,A        the pad, column 0
		0x18, 0xFF, 0x90,               // INC R0 ; MOV A,R7 ; MOVX @R0,A           the turn count
		0x8A, 0x0F, 0x0A, 0x36, 0x4B, 0x17, // 845 ORL P2,#0F ; IN A,P2 ; JT0 84B ; INC A   the expansion P2 (its latch must be 1) and T0
		0x18, 0x90, 0x04, 0x50});       // 84B INC R0 ; MOVX @R0,A
	put(0x850, {0xBD, 0x00, 0xFF,       // MOV R5,#0 ; MOV A,R7                     one byte of every cartridge page
		0x34, 0xFD, 0x6D, 0xAD, 0xFF, 0x54, 0xFD, 0x6D, 0xAD, 0xFF, 0x74, 0xFD, 0x6D, 0xAD, 0xFF, 0x94, 0xFD, 0x6D, 0xAD,
		0xFF, 0xB4, 0xFD, 0x6D, 0xAD, 0xFF, 0xD4, 0xFD, 0x6D, 0xAD, 0xFF, 0xF4, 0xFD, 0x6D,
		0xAD, 0x18, 0x90,               // MOV R5,A ; INC R0 ; MOVX @R0,A           their sum
		0xB8, 0x20, 0x80, 0x17, 0x57, 0x90, // MOV R0,#20 ; MOVX A,@R0 ; INC A ; DA A ; MOVX @R0,A   read, change, write
		0xFF, 0x53, 0x01, 0xC6, 0x8B,   // MOV A,R7 ; ANL A,#1 ; JZ 88B             a sound every second turn
		0xFF, 0x47, 0xA9,               // MOV A,R7 ; SWAP A ; MOV R1,A
		0xE5, 0x14, 0x1B, 0xF5, 0xC5});
	put(0x88B, {0x04, 0x30});
	if (0x850 + 3 + 33 + 3 + 6 + 5 + 3 + 5 > 0x88B) { puts("FAIL av_sim: the test cartridge overlaps"); exit(1); }
	for (int i = 0x850 + 3 + 33 + 3 + 6 + 5 + 3 + 5; i < 0x88B; i++) cart[i] = 0;          // NOP
}
int main(int argc, char **argv) {
	VerilatedContext cx; cx.commandArgs(argc, argv);
	int frames = 30; bool pic = false; setvbuf(stdout, nullptr, _IOLBF, 0);
	for (int i = 1; i < argc; i++) {
		if (!strncmp(argv[i], "+frames=", 8)) frames = atoi(argv[i] + 8);
		if (!strcmp(argv[i], "+pic")) pic = true;
	}
	make_cart();
	Vav_sim_tb t(&cx);
	t.rst = 1; t.status[0] = 1u << 7 | 2;                 // Custom Palette, Simulate Mirror
	uint64_t cyc = 0; const uint64_t H0 = 1469598103934665603ull; uint64_t h = H0, hc = H0, hcf = 0, ha = H0, haf = 0; int bad = 0;
	bool ocs = 0, orv = 0, ohs = 0, ovs = 0, ode = 0; uint64_t lasths = 0; int lines = 0, frame = 0, settled = 0; long lit = 0;
	uint16_t oaud = 0; long audedges = 0; unsigned pages = 0;
	int load = -200; const int NLOAD = 4096 + 16; std::vector<std::string> img; std::string row; bool any = false;
	static const uint8_t pal[16] = {0x82,0x82,0x14,0x51,0x73,0x56,0x30,0x5A,0x5F,0x1A,0x3B,0x49,0,0,0,0};
	while (frame < frames) {
		t.clk = 0; t.eval(); t.clk = 1; t.eval(); cyc++;
		if (t.csys && !ocs) {
			// inputs change after clk_sys's edge; the load is over before the core's own power-on reset ends (6316 clocks)
			load++;
			int n = load >= 0 && load < NLOAD ? load : -1;
			t.rst = load < -100;
			t.dl = load >= -10 && load < NLOAD + 10; t.index = n >= 4096 ? 3 : 1; t.wr = n >= 0;
			if (n >= 0) { t.a = n < 4096 ? n : n - 4096; t.d = n < 4096 ? cart[n] : pal[n - 4096]; }
			if (load >= NLOAD + 10) t.dl = 0;
			// pads: one button for 5 frames of 699 x 261 clocks, on pad 0 then pad 1. By clocks: a random start counts extra frames
			int p = load > 0 ? load / (699 * 261) : 0, k = p / 5 % 9;
			t.joy0 = (k && !(p / 45 & 1)) ? 1u << (k - 1) : 0; t.joy1 = (k && (p / 45 & 1)) ? 1u << (k - 1) : 0;
			t.eval();
			// sound and cartridge bus, each hashed on clk_sys from one raster frame to the next: clk_vid's divider does not move the window
			hc = (hc ^ ((uint64_t)t.cart_a | (uint64_t)t.cart_rd << 12)) * 1099511628211ull; ha = (ha ^ t.aud) * 1099511628211ull;
			if (t.rvs && !orv) { hcf = hc; haf = ha; hc = ha = H0; }
			orv = t.rvs;
			if (t.cart_rd) pages |= 1u << (t.cart_a >> 8);
		}
		ocs = t.csys;
		uint64_t v = (uint64_t)t.r | (uint64_t)t.g << 8 | (uint64_t)t.b << 16 | (uint64_t)t.hs << 24 | (uint64_t)t.vs << 25 |
			(uint64_t)t.de << 26 | (uint64_t)t.ce << 27;
		h = (h ^ v) * 1099511628211ull;
		if (t.aud != oaud) audedges++;
		oaud = t.aud;
		if (t.hs && !ohs) {
			if (settled > 1 && cyc - lasths != 699 * 4) { bad++; if (bad < 5) printf("FAIL av_sim: line of %llu clk_vid, not 2796\n", (unsigned long long)(cyc - lasths)); }
			lasths = cyc; lines++;
		}
		ohs = t.hs;
		if (t.ce) {
			if (t.de) { bool on = t.r == 0x82; lit += on; row += on ? '#' : '.'; any = true; }
			else if (any) { img.push_back(row); row.clear(); any = false; }
		}
		if (t.vs && !ovs) {
			if (settled > 1 && lines != 261) { bad++; printf("FAIL av_sim: frame of %d lines, not 261\n", lines); }
			printf("frame %d video %016llx cpu %016llx lit %ld sound %016llx audio %ld at %llu\n", frame, (unsigned long long)h, (unsigned long long)hcf, lit, (unsigned long long)haf, audedges, (unsigned long long)cyc);
			if (pic && frame == frames - 1) for (auto &x : img) puts(x.c_str());
			if (load > 7000) settled++;      // frames after the core's power-on reset
			frame++; lines = 0; lit = 0; img.clear(); h = H0;
		}
		ovs = t.vs;
	}
	printf("aspect %d:%d pages %04x\n", t.arx, t.ary, pages);
	if (pages != 0xFF01u) { bad++; printf("FAIL av_sim: cartridge pages read %04x, not ff01\n", pages); }
	if (audedges < 10) { bad++; printf("FAIL av_sim: %ld sound edges\n", audedges); }
	printf("%s: av_sim run, %d frames, %d failures\n", bad ? "FAILED" : "PASSED", frames, bad);
	t.final(); return bad != 0;
}
