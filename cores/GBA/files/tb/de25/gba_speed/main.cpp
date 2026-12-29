// SPDX-License-Identifier: GPL-3.0-or-later
// usage: Vsys BIOS.bin CART.bin LOCKSPEED CPUTURBO : one line a phase of cart.s: GBA cycles it took and cycles the console was late
#include "Vsys.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <vector>
static std::vector<unsigned char> rd(const char *n) {
	std::vector<unsigned char> v; FILE *f = fopen(n, "rb"); int c;
	while (f && (c = fgetc(f)) != EOF) v.push_back(c);
	if (f) fclose(f);
	while (v.size() & 3) v.push_back(0);
	return v;
}
int main(int argc, char **argv) {
	Verilated::commandArgs(argc, argv);
	Vsys *t = new Vsys; unsigned long n = 0, last = 0; unsigned miss0 = 0;
	auto tick = [&]() { t->clk = 1; t->eval(); t->clk = 0; t->eval(); n++; };
	auto bios = rd(argv[1]), cart = rd(argv[2]);
	t->lock = atoi(argv[3]); t->turbo = atoi(argv[4]);
	t->on = 0; t->lw = 0; t->bw = 0; tick(); tick();   // the first edge after the start is not seen
	for (size_t i = 0; i < bios.size() / 4; i++) {
		t->ba = i; t->bd = bios[4*i] | bios[4*i+1] << 8 | bios[4*i+2] << 16 | (unsigned)bios[4*i+3] << 24; t->bw = 1; tick();
	}
	t->bw = 0;
	for (size_t i = 0; i < cart.size() / 2; i++) { t->la = 0xC0000 / 2 + i; t->ld = cart[2*i] | cart[2*i+1] << 8; t->lw = 1; tick(); }
	t->lw = 0; for (int i = 0; i < 100; i++) tick();
	t->on = 1; n = 0;
	while (n < 60000000) {
		tick();
		if (t->mark) {
			if (!t->mark_d) { printf("END late %u clocks %lu\n", t->missing, n); return 0; }
			printf("phase %u took %lu late %u\n", t->mark_d - 1, (n - last) / 6, t->missing - miss0);
			last = n; miss0 = t->missing;
		}
	}
	printf("TIMEOUT\n"); return 1;
}
