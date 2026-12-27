// SPDX-License-Identifier: GPL-3.0-or-later
// atom_lock.sh's machine: upstream's sim.v with a random keyboard, joysticks, mouse and settings. Prints running sums of
// the CPU's bus, the picture, the sound and the rest each 2^19 edges. Vtop SEED EDGES [raw]; atom192k.hex in the working directory
#include <verilated.h>
#include "Vtop.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
static uint64_t rs;
static uint32_t rnd() { rs ^= rs << 13; rs ^= rs >> 7; rs ^= rs << 17; return (uint32_t)(rs >> 16); }
static void mix(uint64_t &h, uint64_t v) { h = (h ^ v) * 0x100000001b3ULL; h ^= h >> 29; }
double sc_time_stamp() { return 0; }
int main(int argc, char **argv) {
	Verilated::commandArgs(argc, argv);
	uint64_t seed = strtoull(argv[1], 0, 0), edges = strtoull(argv[2], 0, 0);
	rs = seed * 0x9E3779B97F4A7C15ULL + 1;
	Vtop *t = new Vtop;
	t->clk_42 = 0; t->clk_32 = 0; t->reset = 1; t->turbo_default = seed & 3; t->bbc_mode = (seed >> 2) & 1;
	t->layout = rnd() & 3; t->charset = rnd() & 1; t->dark_background = rnd() & 1; t->border_en = rnd() & 1;
	t->speaker_en = 1; t->sid_en = 1; t->tape_audio_en = 1; t->tape_fast_sel = 1; t->tape_overlay_en = 1;
	t->eval();
	uint64_t n42 = 11640, n32 = 15625, cpu = 0, vid = 0, snd = 0, rest = 0;
	uint64_t cyc = 0, wrv = 0, wrio = 0, lit = 0, v80 = 0, au = 0, rounds = 0; int last = 0;
	for (uint64_t n = 1; n <= edges; n++) {
		uint64_t now = n42 < n32 ? n42 : n32;
		bool r32 = false, r42 = false;
		if (n42 == now) { t->clk_42 ^= 1; r42 = t->clk_42; n42 += 11640; }
		if (n32 == now) { t->clk_32 ^= 1; r32 = t->clk_32; n32 += 15625; }
		t->eval();
		mix(vid, (uint64_t)t->VGA_R << 40 | (uint64_t)t->VGA_G << 32 | (uint64_t)t->VGA_B << 24 | t->VGA_HS << 6 | t->VGA_VS << 5 | t->VGA_HB << 4 | t->VGA_VB << 3 | t->CE_PIXEL << 2 | t->VGA_F1 << 1 | t->VGA80_ON);
		mix(cpu, (uint64_t)t->dbg_cpu_addr << 24 | t->dbg_cpu_din << 16 | t->dbg_cpu_dout << 8 | t->dbg_cpu_rw << 1 | t->dbg_cpu_clken);
		mix(snd, (uint64_t)t->AUDIO_L << 1 | t->cas_out);
		mix(rest, (uint64_t)t->dbg_pa << 8 | t->dbg_irq_n << 7 | t->dbg_turbo << 5 | t->dbg_sdss << 4 | t->dbg_kb_shift << 1 | t->dbg_kb_ctrl);
		if (argc > 3) printf("%llu cpu %04x %02x %02x %d %d rgb %06x %d%d%d%d ce %d snd %04x cas %d pa %02x irq %d sd %d kb %d%d\n", (unsigned long long)n, t->dbg_cpu_addr, t->dbg_cpu_din, t->dbg_cpu_dout, t->dbg_cpu_rw, t->dbg_cpu_clken,
			t->VGA_R << 16 | t->VGA_G << 8 | t->VGA_B, t->VGA_HS, t->VGA_VS, t->VGA_HB, t->VGA_VB, t->CE_PIXEL, t->AUDIO_L, t->cas_out, t->dbg_pa, t->dbg_irq_n, t->dbg_sdss, t->dbg_kb_shift, t->dbg_kb_ctrl);
		if (r32) {
			if (t->dbg_cpu_clken) {
				cyc++;
				if (!t->dbg_cpu_rw) { wrv += (t->dbg_cpu_addr >> 13) == 4; wrio += (t->dbg_cpu_addr >> 12) == 11; rounds += t->dbg_cpu_addr == 0x50; }
			}
			if ((int)t->AUDIO_L != last) { au++; last = t->AUDIO_L; }
			if (now > 2000000) t->reset = 0;
			uint32_t x = rnd();
			if (x % 1200000 == 0) {                 // a key pressed, then let go; F1-F4 set the speed, F10-F12 break
				static const uint8_t fkey[8] = { 0x05, 0x06, 0x04, 0x0C, 0x09, 0x01, 0x78, 0x07 };
				static uint32_t held = 0;
				uint32_t k = rnd();
				held = held ? held & 0xFF : 0x200 | (k & 0x7000 ? k & 0x7F : fkey[k & 7]);
				t->ps2_key = ((t->ps2_key ^ 0x400) & 0x400) | held;
				if (!(held & 0x200)) held = 0;
			}
			if (x % 300000 == 1) { t->joy1 = rnd() & 0x1F; t->joy2 = rnd() & 0x1F; }
			if (x % 200000 == 2) t->ps2_mouse = ((t->ps2_mouse ^ 0x1000000) & 0x1000000) | (rnd() & 0xFFFF07) | 8;
			if (x % 50000 == 3) t->cas_in = !t->cas_in;
		}
		if (r42 && t->CE_PIXEL) { lit += (t->VGA_R | t->VGA_G | t->VGA_B) != 0; v80 += t->VGA80_ON; }
		if ((n & 0x7FFFF) == 0) printf("LOCK %llu cpu %016llx vid %016llx snd %016llx rest %016llx\n", (unsigned long long)n, (unsigned long long)cpu, (unsigned long long)vid, (unsigned long long)snd, (unsigned long long)rest);
	}
	printf("COVER cycles %llu video-writes %llu device-writes %llu lit %llu vga80 %llu sound %llu rounds %llu\n", (unsigned long long)cyc, (unsigned long long)wrv, (unsigned long long)wrio,
	       (unsigned long long)lit, (unsigned long long)v80, (unsigned long long)au, (unsigned long long)rounds);
	return 0;
}
