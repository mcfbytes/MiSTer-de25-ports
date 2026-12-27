// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/tsconf_wc.sh: the clocks, the two ROMs' download, the mounted image and the host that serves its sectors.
// Vtb ROM0 ROM1 IMAGE OUT MS WAIT_US BYTE_US: writes OUT_NNNN.ppm each 25th frame. The image is never written to.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <string>
#include <sys/mman.h>
#include <unistd.h>
#include <vector>
using u8 = unsigned char;

static std::vector<u8> file(const char *n, size_t len) {
	std::vector<u8> v(len);
	FILE *f = fopen(n, "rb");
	if (!f || fread(v.data(), 1, len, f) != len) { printf("FAIL %s\n", n); exit(2); }
	fclose(f);
	return v;
}

int main(int argc, char **argv) {
	if (argc < 8) return 2;
	auto rom = file(argv[1], 65536), gs = file(argv[2], 32768);
	int fd = open(argv[3], O_RDONLY);
	if (fd < 0) { printf("FAIL %s\n", argv[3]); return 2; }
	size_t size = lseek(fd, 0, SEEK_END);
	u8 *img = (u8 *)mmap(nullptr, size, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0);
	if (img == MAP_FAILED) { printf("FAIL %s\n", argv[3]); return 2; }
	const std::string out = argv[4];
	const long end = atof(argv[5]) * 84000, wait = atof(argv[6]) * 84;
	const double gap = atof(argv[7]) * 84;
	auto *t = new Vtb;
	const int W = 2048, H = 1024;
	std::vector<u8> fb(W * H * 3);
	int ph = 0, x = 0, y = 0, wide = 0, frames = 0, seq = 0, st = 0, b = 0;
	bool pv = false, ph_ = false, pc = false, dir = false;
	long cyc = 0, n = 0, at = 0, due = 0, sectors = 0;
	double next = 0;
	unsigned lba = 0;
	t->status[0] = 1;
	t->img_size = size;
	while (cyc < end) {
		ph = ph == 11 ? 0 : ph + 1;                 // a step is 3 ns: clk 84 MHz, clkv 56, the two forms of fclk 28
		switch (ph) {
			case 0: t->clk = t->clkv = t->f17 = t->f50 = 1; break;
			case 2: t->clk = t->f17 = 0; break;
			case 3: case 9: t->clkv = 0; break;
			case 4: case 8: t->clk = 1; break;
			case 6: t->clk = t->f50 = 0; t->clkv = 1; break;
			case 10: t->clk = 0; break;
			default: continue;
		}
		t->eval();
		if (t->clkv && !pc) {
			if (t->CE && t->DE) {
				if (x < W && y < H) { u8 *p = &fb[(y * W + x) * 3]; p[0] = t->R; p[1] = t->G; p[2] = t->B; }
				if (++x > wide) wide = x;
			}
			if (t->HS && !ph_) { if (x) y++; x = 0; }
			if (t->VS && !pv) {
				if (++frames % 25 == 0) {
					char no[16];
					snprintf(no, sizeof no, "_%04d.ppm", frames);
					if (FILE *f = fopen((out + no).c_str(), "wb")) {
						fprintf(f, "P6 %d %d 255\n", wide < W ? wide : W, y < H ? y : H);
						for (int j = 0; j < y && j < H; j++) fwrite(&fb[j * W * 3], 3, wide < W ? wide : W, f);
						fclose(f);
					}
				}
				x = y = wide = 0;
			}
			ph_ = t->HS; pv = t->VS;
		}
		pc = t->clkv;
		if (ph != 2 && ph != 6 && ph != 10) continue;
		cyc++;                                      // the host acts after clk's falling edge
		if (cyc == 8400) t->lock = 1;
		t->ioctl_wr = 0;
		t->sd_buff_wr = 0;
		if (cyc >= at) switch (seq) {
			case 0: if (cyc > 33600) { seq = 1; n = 0; t->ioctl_index = 0x40; t->ioctl_download = 1; at = cyc + 20; } break;
			case 1: case 4: {
				auto &r = seq == 1 ? gs : rom;
				if (n == (long)r.size()) { t->ioctl_download = 0; seq++; at = cyc + (seq == 5 ? 1000 : 100); break; }
				t->ioctl_addr = n; t->ioctl_dout = r[n++]; t->ioctl_wr = 1; at = cyc + 16;
				break;
			}
			case 2: t->img_mounted = 1; seq = 3; at = cyc + 200; break;
			case 3: t->img_mounted = 0; seq = 4; n = 0; t->ioctl_index = 0; t->ioctl_download = 1; at = cyc + 20; break;
			case 5: t->status[0] = 0; seq = 6; break;
			default: break;
		}
		switch (st) {
			case 0: if (t->sd_rd || t->sd_wr) { st = 1; due = cyc + 1680; } break;
			case 1:                                 // the host reads the request, then finds the data
				if (cyc < due) break;
				if (!t->sd_rd && !t->sd_wr) { st = 0; break; }
				dir = t->sd_wr; lba = t->sd_lba; st = 2; due = cyc + wait;
				break;
			case 2: if (cyc >= due) { t->sd_ack = 1; b = 0; next = cyc + 84; st = 3; sectors++; } break;
			case 3: {
				if (cyc < next) break;
				size_t a = (size_t)lba * 512 + b;
				if (dir && b && a - 1 < size) img[a - 1] = t->sd_buff_din;
				if (b == 512) { st = 4; due = cyc + 420; break; }
				t->sd_buff_addr = b++;
				t->sd_buff_dout = a < size ? img[a] : 0;
				t->sd_buff_wr = !dir;
				next += gap;
				break;
			}
			default: if (cyc >= due) { t->sd_ack = 0; st = 0; }
		}
	}
	printf("END %ld sectors served, %d frames\n", sectors, frames);
	return 0;
}
