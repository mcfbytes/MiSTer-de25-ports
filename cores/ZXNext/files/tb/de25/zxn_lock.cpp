// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/zxn_lock.sh: the whole machine (zxnext_top), the DE10's text beside the DE25's, one step per edge of 56 MHz. Vup's CPU,
// 14 and 7 MHz clocks rise and fall in the same instant as CLK_28, so its registers read each other's old values. Its CPU clock's level is
// what the DE25's enables announce; upstream's own generator runs too and must give the same level after every edge.
// Each side has its own SDRAM with the controller's timing. Every output is compared after every edge. usage: sim IMAGE SEED MILLIONS
#include "Vnew.h"
#include "Vup.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <set>
#include <vector>
typedef unsigned long long u64;
double sc_time_stamp() { return 0; }
static u64 rs;
static unsigned rnd(unsigned n) { rs ^= rs << 13; rs ^= rs >> 7; rs ^= rs << 17; return (rs >> 11) % n; }

struct Ram {                                     // de25/rtl/sdram_a5.sv as the core sees it, in clocks of 56 MHz
	std::vector<unsigned char> m; int a_cnt = 0, b_cnt = 0; bool a_old = false, b_old = false, wr = false; unsigned a_ad = 0, b_ad = 0; unsigned char d = 0;
	u64 nr = 0, nw = 0, nb = 0;
	template <class V> void step(V *v) {
		if (a_cnt && !--a_cnt) { v->CPU_WAIT = 0; if (wr) m[a_ad] = d; else v->RAM_A_DI = m[a_ad]; }
		if (v->RAM_A_REQ && !a_old) { a_ad = v->RAM_A_ADDR; wr = v->RAM_A_RD_n; d = v->RAM_A_DO; a_cnt = 4; v->CPU_WAIT = 1; (wr ? nw : nr)++; }
		a_old = v->RAM_A_REQ;
		if (b_cnt && !--b_cnt) v->RAM_B_DI = m[b_ad];
		if (v->RAM_B_REQ != b_old) { b_old = v->RAM_B_REQ; b_ad = v->RAM_B_ADDR; b_cnt = 5; nb++; }
	}
};

int main(int argc, char **argv) {
	VerilatedContext ctx; ctx.randReset(0);
	Vnew *A = new Vnew(&ctx); Vup *U = new Vup(&ctx);
	unsigned seed = atoi(argv[2]); u64 steps = atof(argv[3]) * 1e6; rs = seed * 7919ull + 12345;
	Ram ra, ru; ra.m.resize(1 << 21); FILE *f = fopen(argv[1], "rb");
	if (!f || fread(ra.m.data(), 1, 1 << 21, f) != 1 << 21) { puts("FAIL: no image"); return 2; }
	ru.m = ra.m;
#define BOTH(p, x) do { unsigned x_ = (x); A->p = x_; U->p = x_; } while (0)
	BOTH(g_machine_id, 0xDA); BOTH(g_board_issue, 0); BOTH(SW_RESET, 1); BOTH(HW_RESET, 0); BOTH(sd_miso_i, 1); BOTH(i2c_sda_i, 1); BOTH(uart_rx_i, 1);
	BOTH(center, seed & 1); BOTH(ear_port_i, 1);
	A->CLK_28 = A->CLK_56 = U->CLK_28 = U->CLK_7 = U->CLK_14 = 0; U->tb_cpu = 1; A->eval(); U->eval();
	unsigned div = 0, cpu = 1, key = 0, mouse = 0, uart = 0; int bad = 0;
	u64 cpu_edges = 0, speed_n[4] = {0}, pages = 0, seen0[24] = {0}, seen1[24] = {0}; unsigned a_last = 0;
	std::set<unsigned> colours, pageset; unsigned frames = 0, vs = 1; u64 sound = 0; unsigned al = 0;
	static const unsigned char keys[] = {0x1C, 0x32, 0x21, 0x23, 0x24, 0x2B, 0x16, 0x1E, 0x29, 0x5A, 0x12, 0x14, 0x11, 0x66, 0x4E, 0x55};
	for (u64 n = 0; n < steps && bad < 12; n++) {
		bool rise = !(n & 1), r = A->tb_ce_r, fl = A->tb_ce_f;
		cpu = r ? 1 : fl ? 0 : cpu; cpu_edges += r;
		if (rise) { U->CLK_7 = (div & 3) == 0 ? 1 : (div & 3) == 2 ? 0 : U->CLK_7; U->CLK_14 = !(div & 1); div++; }
		A->CLK_28 = U->CLK_28 = rise; A->CLK_56 = 1; U->tb_cpu = cpu;
		A->eval(); U->eval(); U->tb_speed = U->tb_speed_o; U->eval();
		int i = 0;
#define CMP(p) do { u64 a_ = A->p, u_ = U->p; if (a_ != u_) { if (bad++ < 12) printf("BAD step %llu (frame %u) " #p ": DE25 %llx, DE10 %llx\n", n, frames, a_, u_); } \
	seen0[i] |= ~a_; seen1[i] |= a_; i++; } while (0)
		CMP(RGB); CMP(RGB_VS_n); CMP(RGB_HS_n); CMP(RGB_VB_n); CMP(RGB_HB_n); CMP(RGB_NTSC); CMP(audio_L); CMP(audio_R); CMP(mic_port_o); CMP(CPU_SPEED);
		CMP(RAM_A_ADDR); CMP(RAM_A_REQ); CMP(RAM_A_RD_n); CMP(RAM_A_DO); CMP(RAM_B_ADDR); CMP(RAM_B_REQ); CMP(sd_cs0_n_o); CMP(sd_cs1_n_o); CMP(sd_sclk_o);
		CMP(sd_mosi_o); CMP(i2c_scl_o); CMP(i2c_sda_o); CMP(uart_tx_o); CMP(esp_reset_o);
		if (n > 8 && U->tb_gen != cpu) { if (bad++ < 12) printf("BAD step %llu: the CPU clock: upstream's generator %d, the enables %d\n", n, U->tb_gen, cpu); }
		A->CLK_56 = 0; A->eval();
		ra.step(A); ru.step(U);
		speed_n[A->CPU_SPEED]++; if (A->RGB_VB_n && A->RGB_HB_n) colours.insert(A->RGB);
		if (A->RGB_VS_n && !vs) frames++;
		vs = A->RGB_VS_n; sound += A->audio_L != al; al = A->audio_L;
		if (ra.a_cnt == 4 && !ra.wr && !(ra.a_ad & 0x1FFF) && ra.a_ad >= 0xC0000 && ra.a_ad != a_last) { a_last = ra.a_ad; pages++; pageset.insert(ra.a_ad >> 13); }
		if (rise) {
			if (n == 2000) BOTH(SW_RESET, 0);
			if (!rnd(400000)) { key = (key ^ 0x400) & 0x400 | rnd(2) << 9 | keys[rnd(sizeof keys)]; BOTH(ps2_key, key); }
			if (!rnd(200000)) { mouse = (mouse ^ 0x1000000) & 0x1000000 | rnd(1 << 24); BOTH(ps2_mouse, mouse); BOTH(ps2_mouse_ext, rnd(256)); }
			if (!rnd(300000)) { BOTH(joy_left, rnd(4096)); BOTH(joy_right, rnd(4096)); }
			if (!rnd(9000)) BOTH(ear_port_i, rnd(2));
			if (!rnd(40)) BOTH(sd_miso_i, rnd(2));
			if (!rnd(3000)) BOTH(i2c_sda_i, rnd(2));
			if (n % 486 == 0) { uart = uart ? uart - 1 : rnd(3) ? 0 : 10; BOTH(uart_rx_i, uart == 10 ? 0 : uart > 1 ? rnd(2) : 1); }   // 115200 baud
		}
	}
	unsigned dead = 0;
	static const char *nm[] = {"RGB", "RGB_VS_n", "RGB_HS_n", "RGB_VB_n", "RGB_HB_n", "RGB_NTSC", "audio_L", "audio_R", "mic_port_o", "CPU_SPEED", "RAM_A_ADDR", "RAM_A_REQ",
		"RAM_A_RD_n", "RAM_A_DO", "RAM_B_ADDR", "RAM_B_REQ", "sd_cs0_n_o", "sd_cs1_n_o", "sd_sclk_o", "sd_mosi_o", "i2c_scl_o", "i2c_sda_o", "uart_tx_o", "esp_reset_o"};
	static const unsigned w[] = {511, 1, 1, 1, 1, 0, 4095, 4095, 1, 3, 0x1FFFFF, 1, 1, 255, 0x7FFFF, 1, 1, 1, 1, 1, 1, 1, 1, 0};
	printf("outputs that never moved:");
	for (int i = 0; i < 24; i++) if (unsigned d = w[i] & ~(seen0[i] & seen1[i])) { printf(" %s(%x)", nm[i], d); dead++; }
	unsigned v = (0x3E + 0x20) * 8192 + 0x1E00;
	printf("%s\nseed %u: %u frames, %llu CPU clocks, steps at each speed %llu %llu %llu %llu, %llu code pages run (%zu different), %llu reads, %llu writes, %llu Layer 2 fetches, "
		"%zu colours, %llu sound steps, %u interrupts\n", dead ? "" : " none", seed, frames, cpu_edges, speed_n[0], speed_n[1], speed_n[2], speed_n[3], pages, pageset.size(),
		ra.nr, ra.nw, ra.nb, colours.size(), sound, ra.m[v + 2] | ra.m[v + 3] << 8);
	if (ra.m != ru.m) { puts("BAD the two SDRAMs differ at the end"); bad++; }
	if (bad) { printf("FAIL seed %u: %d differences\n", seed, bad); return 1; }
	if (steps >= 20000000 && (pages < steps / 10000000 || colours.size() < 25 || sound < 300 || !ra.nb)) { printf("FAIL seed %u: the program did too little\n", seed); return 1; }
	printf("PASS seed %u: %llu steps, every output equal after every edge\n", seed, steps); return 0;
}
