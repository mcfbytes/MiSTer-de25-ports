// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of chf_core for tb/de25/chf_boot.sh: boots the console, presses a button, loads three small cartridges made here.
#include "Vchf_core.h"
#include "verilated.h"
#include <cstdio>
#include <set>
#include <string>
#include <vector>

static Vchf_core *t;
static int fails = 0;
static void check(bool ok, const char *what) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); fails += !ok; }

static void clk() { t->clk = 0; t->eval(); t->clk = 1; t->eval(); }

struct Frame { std::vector<unsigned> px; int clocks = 0, lines = 0; };

// from one start of vsync to the next
static Frame frame()
{
	Frame f; int g = 0;
	while (t->vga_vs && g++ < 200000) clk();
	while (!t->vga_vs && g++ < 200000) clk();
	bool hs = t->vga_hs, vs = true;
	for (int i = 0; i < 200000; i++) {
		clk(); f.clocks++;
		if (t->vga_hs && !hs) f.lines++;
		hs = t->vga_hs;
		if (t->vga_de) f.px.push_back(t->vga_r << 16 | t->vga_g << 8 | t->vga_b);
		if (t->vga_vs && !vs) break;
		vs = t->vga_vs;
	}
	return f;
}

static void run(int frames) { for (int i = 0; i < frames; i++) frame(); }

static void show(const Frame &f)
{
	const int w = 207;                       // hposp 1..207
	std::string names = " #*+o@%=";
	std::vector<unsigned> seen;
	for (size_t y = 0; y * w + w <= f.px.size(); y += 4) {
		std::string l;
		for (int x = 0; x < w; x += 2) {
			unsigned p = f.px[y * w + x]; size_t i = 0;
			while (i < seen.size() && seen[i] != p) i++;
			if (i == seen.size()) seen.push_back(p);
			l += names[i % names.size()];
		}
		while (!l.empty() && l.back() == ' ') l.pop_back();
		if (!l.empty()) printf("  |%s\n", l.c_str());
	}
}

static void load(const std::vector<int> &c)
{
	t->ioctl_download = 1;
	for (int i = 0; i < 40; i++) clk();
	for (size_t a = 0; a < c.size(); a++) {
		t->ioctl_addr = a; t->ioctl_dout = c[a];
		t->ioctl_wr = 1; clk(); t->ioctl_wr = 0;
		for (int i = 0; i < 5; i++) clk();
	}
	t->ioctl_download = 0;
}

// a cartridge that sends the byte at ADDR to port 5: its top two bits choose the tone
static std::vector<int> cart(int size, int addr)
{
	std::vector<int> c(size, 0x2B);          // NOP
	const int code[] = {0x55, 0x00, 0x2A, addr >> 8, addr & 255, 0x16, 0xB5, 0x90, 0xFF};
	for (int i = 0; i < 9; i++) c[i] = code[i];
	return c;
}

// rising edges of the sound in 2^20 clocks
static int tone()
{
	int n = 0, a = t->audio_l != 0;
	for (int i = 0; i < 1 << 20; i++) { clk(); int b = t->audio_l != 0; n += b && !a; a = b; }
	return n;
}

int main()
{
	t = new Vchf_core;
	t->reset = 1; t->pll_locked = 0;
	for (int i = 0; i < 100; i++) clk();
	t->pll_locked = 1; t->reset = 0;
	run(120);
	Frame f = frame();
	printf("frame: %d clocks, %d lines, %zu dots shown\n", f.clocks, f.lines, f.px.size());
	check(f.clocks == 228 * 262 && f.lines == 262, "228 x 262 clocks a frame");
	show(f);
	std::set<unsigned> c(f.px.begin(), f.px.end());
	check(c.size() >= 2, "the boot screen is not blank");
	t->joystick_0 = 1 << 4; run(10); t->joystick_0 = 0; run(120);
	Frame g = frame();
	show(g);
	check(g.px != f.px, "button 1 changes the picture (Hockey)");

	std::vector<int> k4 = cart(4096, 0x17FF); k4[4095] = 0x40;
	load(k4); run(30); int n = tone();
	printf("4 KB cartridge, its last byte 40h: %d periods\n", n);
	check(n == 256, "the last byte of 4 KB is read: the tone of clk / 4096");
	std::vector<int> k2 = cart(2048, 0x17FF);
	load(k2); run(30); n = tone();
	printf("2 KB cartridge after it, same address: %d periods\n", n);
	check(n == 0, "what is past a 2 KB image reads 0");
	k2 = cart(2048, 0x0FFF); k2[2047] = 0x80;
	load(k2); run(30); n = tone();
	printf("2 KB cartridge, its last byte 80h: %d periods\n", n);
	check(n == 128, "the last byte of 2 KB is read: the tone of clk / 8192");

	printf("%s: chf_boot, %d failures\n", fails ? "FAILED" : "PASSED", fails);
	delete t;
	return fails != 0;
}
