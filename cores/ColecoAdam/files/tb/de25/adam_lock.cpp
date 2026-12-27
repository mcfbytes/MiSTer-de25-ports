// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/adam_lock.sh: upstream's machine (Vup) and the port's (Va5) on the same clocks and the same host, compared
// after every clock edge. usage: lock DIR SEED MCLOCKS [uart|garbage|raw]
#include "Vup.h"
#include "Va5.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <random>
#include <string>
#include <vector>
typedef unsigned long long u64;
typedef std::vector<uint8_t> Bytes;
static VerilatedContext cu, ca;
static Vup *U; static Va5 *A;
static u64 n = 0; static int bad = 0; static bool dirty = true, off = false, uart = false, garbage = false, raw = false;
static std::mt19937 rg;
static unsigned R(unsigned m) { return rg() % m; }
#define BOTH(f, v) do { const auto v_ = (v); U->f = v_; A->f = v_; dirty = true; } while (0)
static std::map<std::string, u64> cov;
static uint32_t seen0[5], seen1[5];
static void differ(const char *what, u64 u, u64 a) {
	if (bad++ < 12) printf("DIFF clock %llu %s: upstream %llx, port %llx (cpu %08x, map %x)\n", n, what, u, a, U->cpu, U->map);
	if (bad == 12) printf("...\n");
}
static void compare(int edge) {
#define EQ(f) if (U->f != A->f) differ(#f, U->f, A->f)
	const bool run = U->ctl >> 15 & 1, rdn = U->cpu >> 28 & 1, en = U->ctl >> 11 & 1;
	EQ(cpu); EQ(pix); EQ(vga); EQ(snd); EQ(rd); EQ(wr); EQ(prn);
	EQ(ctl); EQ(map); EQ(hit); EQ(eng);
	// `garbage` puts noise on a RAM's output when the other port writes that byte: only what is used then counts
	if (run && (!garbage || (!rdn && en))) EQ(din);
	// `absent` (bit 6) follows the bank register, which the port's reset clears a clock later: it counts in an access only
	const u64 used = (U->hit >> 6 & 3) == 3 ? ~64ull : ~0ull;
	if (!garbage) { if ((U->mem ^ A->mem) & used) differ("mem", U->mem, A->mem); EQ(dma); } else { if (U->dma >> 25) EQ(dma); if ((U->mem ^ A->mem) & 0xff & used) differ("mem", U->mem, A->mem); }
	if (!edge) return;
	for (int i = 0; i < 8; i++) if ((U->rd | U->wr) >> i & 1) { if (U->lba[i] != A->lba[i]) differ("lba", U->lba[i], A->lba[i]); }
	static uint8_t pr = 0, pw = 0; for (int i = 0; i < 8; i++) { if (U->rd & ~pr & 1 << i) cov[i < 4 ? "disk_rd" : "tape_rd"]++; if (U->wr & ~pw & 1 << i) cov[i < 4 ? "disk_wr" : "tape_wr"]++; } pr = U->rd; pw = U->wr;
	static uint8_t ph = 255; static const char *hn[8] = {"ay_read", "psg", "vdp_write", "cart", "ram", "upper_ram", "exp_upper", "exp_lower"};
	if (run) { for (int i = 0; i < 8; i++) if (~U->hit & ph & 1 << i) cov[hn[i]]++; ph = U->hit; }
	static uint32_t pc = ~0u; uint32_t f = pc & ~U->cpu; pc = U->cpu;
	if (run) {
		if (f >> 31) cov["m1"]++;
		if (f >> 25 & 1) cov["cpu_wait"]++;
		if (f >> 24 & 1) cov["bus_taken"]++;
		static uint16_t pk = 0xffff; uint16_t k = pk & ~U->ctl; pk = U->ctl;
		if (k >> 14 & 1) cov["nmi"]++; if (k >> 13 & 1) cov["int"]++; if (k >> 10 & 1) cov["psg_wait"]++;
		if (k >> 5 & 1) cov["cart_wait"]++; if (k >> 4 & 1) cov["exp_wait"]++; if (k >> 1 & 1) cov["eos"]++; if (U->ctl & 1) cov["flash_busy_clk"]++;
	}
	if (U->dma >> 25 & 1) cov["dma_wr"]++;
	if (U->prn >> 8 & 1) cov["printed"]++;
	static int pt = 1; int now = U->prn >> 9 & 1; if (now != pt) cov["serial_edges"]++; pt = now;
	static uint32_t pv = 0; if ((U->pix & ~pv) >> 26 & 1) cov["frames"]++; pv = U->pix;
	uint32_t s[5] = {U->vga & 0x7fffff, U->snd, U->pix, U->mem, (uint32_t)U->din};
	for (int i = 0; i < 5; i++) { seen1[i] |= s[i]; seen0[i] |= ~s[i]; }
}
static unsigned rxsh = 0, rxn = 0, rxt = 0;
static void eval() { U->eval(); A->eval(); }
static void clock1() {
	if (uart) {   // the gateway's side of the wire: bytes at the core's speed, now and then
		if (rxn) { if (!--rxt) { rxt = 512; rxsh = rxsh >> 1 | 512; rxn--; BOTH(rxd, rxn ? rxsh & 1 : 1); } }
		else if (!R(9000)) { static const uint8_t c[] = {0x8f, 0x9f, 0xbf, 0x84, 0x94, 0xb4, 0x92, 0x82}; rxsh = (R(3) ? c[R(8)] : R(256)) << 1 | 512; rxn = 11; rxt = 512; BOTH(rxd, 0); }
	}
	if (dirty) { eval(); dirty = false; if (!off && n > 20) compare(0); }
	U->clk = A->clk = 1; eval(); if (!off && n > 20) compare(1);
	U->clk = A->clk = 0; eval(); if (!off && n > 20) compare(0);
	n++; if (bad > 200) { printf("FAIL too many differences\n"); exit(1); }
}
static void idle(int k) { while (k--) clock1(); }
static Bytes load(const std::string &f) {
	Bytes b; FILE *h = fopen(f.c_str(), "rb"); if (!h) { printf("no %s\n", f.c_str()); exit(2); }
	int c; while ((c = fgetc(h)) != EOF) b.push_back(c); fclose(h); return b;
}
static Bytes disk[8];
static void send(int index, const Bytes &b) {   // the DE10's pace; the port's own is adam_sdram.sh's matter
	BOTH(dl_index, index); BOTH(dl, 1); idle(20);
	for (size_t i = 0; i < b.size(); i++) { BOTH(dl_addr, i); BOTH(dl_data, b[i]); BOTH(dl_wr, 1); clock1(); BOTH(dl_wr, 0); idle(17); }
	idle(20); BOTH(dl, 0); idle(20);
}
// the host's side of the sector slots: one block at a time, a random answer time
static int sl = -1, st = 0, sw = 0; static unsigned sc = 0; static uint32_t sb = 0;
#define RQ(f) (raw ? A->f : U->f)     // `raw`: upstream's side can stand still
static void host() {
	if (st == 0) {
		int q = RQ(rd) | RQ(wr); if (!q) return;
		int i = R(8); while (!(q >> i & 1)) i = (i + 1) % 8;
		sl = i; st = 1; sc = 100 + R(R(4) ? 1500 : 60000);
	} else if (st == 1) {
		if (sc--) return;
		if (!((RQ(rd) | RQ(wr)) >> sl & 1)) { st = 0; return; }
		sw = RQ(wr) >> sl & 1; sb = RQ(lba[sl]); BOTH(ack, 1 << sl); BOTH(ba, 0); st = 2; sc = 0;
	} else if (st == 2) {
		unsigned k = sc++; if (k < 60) return; k -= 60; unsigned by = k >> 2, ph = k & 3;
		if (by == 512) { st = 3; sc = 60 + R(200); return; }
		Bytes &d = disk[sl]; size_t p = (size_t)sb * 512 + by;
		if (sw) {
			if (ph == 0) BOTH(ba, by);
			if (ph == 3) { if (!raw && U->bq[sl] != A->bq[sl]) differ("written byte", U->bq[sl], A->bq[sl]); if (p < d.size()) { if (d[p] != RQ(bq[sl])) cov["disk_bytes_changed"]++; d[p] = RQ(bq[sl]); } }
		} else { if (ph == 0) { BOTH(ba, by); BOTH(bd, p < d.size() ? d[p] : 0); BOTH(bw, 1); } if (ph == 1) BOTH(bw, 0); }
	} else if (st == 3) { if (sc--) return; BOTH(ack, 0); st = 4; sc = 80; }
	else { if (sc--) return; st = 0; }
}
static void hidle(u64 k) { while (k--) { host(); clock1(); } }
static uint32_t status = 0;
#define ST(v) do { status = (v); BOTH(status, status); } while (0)
static void reset() { ST(status | 1); hidle(3000); ST(status & ~1u); }
int main(int argc, char **argv) {
	setvbuf(stdout, 0, _IOLBF, 0);
	std::string dir = argv[1]; unsigned seed = atoi(argv[2]); u64 want = strtoull(argv[3], 0, 10) * 1000000ull;
	uart = argc > 4 && !strcmp(argv[4], "uart"); garbage = argc > 4 && !strcmp(argv[4], "garbage"); raw = argc > 4 && !strcmp(argv[4], "raw"); rg.seed(seed);
	cu.randReset(0); ca.randReset(0); U = new Vup(&cu); A = new Va5(&ca);
	ST(R(6) << 17 | R(2) << 6); BOTH(rst, 1); BOTH(rxd, 1); idle(100); BOTH(rst, 0);
	if (uart) { BOTH(umode, 7); BOTH(uspeed, 1333000); } // 32 clocks a bit
	for (int i = 0; i < 8; i++) if (i != 3 && i != 6) {   // two empty drives
		disk[i] = Bytes(65536); for (auto &x : disk[i]) x = R(256);
		BOTH(size, disk[i].size()); idle(4); BOTH(mounted, 1 << i); idle(40); BOTH(mounted, 0); idle(200);
	}
	off = raw;   // without the repairs the two part after the first unlucky reset
	int phase = 0; u64 start = n; static int tg = 0;
	while (n - start < want) {
		hidle(5000 + R(40000));
		static const int keys[] = {0x1c, 0x32, 0x21, 0x5a, 0x29, 0x16, 0x1e, 0x12, 0x59, 0x14, 0x66, 0x58, 0x15, 0x45, 0x4a, 0x175, 0x172, 0x16b, 0x174, 0x70, 0x69, 0x72, 0x7a, 0x7c, 0x7b};
		unsigned e = R(30);
		if (e < 9) { tg ^= 1; BOTH(ps2_key, tg << 10 | (R(3) > 0) << 9 | keys[R(25)]); }
		else if (e < 11) { BOTH(joy0, R(2) ? 1u << R(20) : R(1 << 20)); BOTH(joy1, 1u << R(20)); }
		else if (e < 13) { BOTH(jl0, R(65536)); BOTH(jr0, R(65536)); BOTH(jl1, R(65536)); BOTH(jr1, R(65536)); }
		else if (e < 16) { BOTH(sp0, (U->sp0 ^ 256) & 256 | R(256)); BOTH(sp1, (U->sp1 ^ 256) & 256 | R(256)); }
		else if (e < 18) ST((status & ~(3u << 15)) | R(4) << 15);
		else if (e < 19) ST(status ^ 1u << 3);
		else if (e < 20) ST(status ^ 1u << 6);
		else if (e < 22) ST((status & ~(7u << 7)) | R(5) << 7);
		else if (e < 23) ST(status ^ 1u << 13);
		else if (e < 24) ST(status ^ 1u << 14);
		else if (e < 25) ST((status & ~(7u << 17)) | R(6) << 17);
		else if (e < 26 && phase != 2 && phase != 3 && !R(6)) { cov["resets"]++; reset(); }
		u64 at = (n - start) * 8 / want;
		if ((int)at > phase) {
			phase = at; printf("phase %d at %llu, map %x\n", phase, n, U->map);
			if (phase == 2) send(1, load(dir + "/cart0"));      // Computer mode: the cartridge's reset, OS-7
			if (phase == 3) send(1, load(dir + "/cart1"));
			if (phase == 4) { reset(); if (uart) { BOTH(umode, 8); } }                      // SmartWRITER again
			if (phase == 6) { ST(status | 1u << 12); hidle(5000); }                         // Console
			if (phase == 6 || phase == 7) send(1, load(dir + "/cart2"));
			if (phase == 7) { BOTH(buttons, 2); hidle(100); BOTH(buttons, 0); }
		}
	}
	bool ok = !bad; bad = 0;
	auto sound_resets = [&]() {     // at each clock of a write to the sound chip
		int hung = 0, tried = 0;
		for (int d = 0; d < 96 && !hung; d++) {
			int lim = 30000000; while ((U->hit >> 1 & 1) && --lim) hidle(1);
			if (!lim) break;
			tried++; hidle(d); ST(status | 1); hidle(1 + d * 7 % 50); ST(status & ~1u); hidle(3000);
			if (raw) {
				u64 fu = 0, fa = 0; uint32_t pu = U->cpu, pa = A->cpu;
				for (int i = 0; i < 20000; i++) { hidle(1); fu += (pu ^ U->cpu) >> 31; fa += (pa ^ A->cpu) >> 31; pu = U->cpu; pa = A->cpu; }
				if (!fa) { ok = false; printf("FAIL the port's CPU stands still after a reset inside a sound write\n"); }
				if (!fu) hung = 1;
			}
		}
		printf("resets inside a sound write: %d%s\n", tried, hung ? ", then upstream's CPU stood still and the port's ran" : "");
		if (raw ? !hung : tried < 96) { ok = false; printf("FAIL coverage: %s\n", raw ? "upstream's CPU did not stand still" : "too few resets"); }
	};
	auto disk_resets = [&]() {      // while a disk write waits for its first sector's flush (7: DISK_WRITE2), and at its edges
		int tried = 0, lost = 0;
		for (int d = 0; d < 12 && !lost; d++) {
			int lim = 30000000, was = 0;
			if (d < 8) while (A->eng != 7 && --lim) hidle(1);
			else while (!(A->eng == 6 && was++ == 508 + d - 8) && --lim) { if (A->eng != 6) was = 0; hidle(1); }     // the last bytes before the flush
			if (!lim) break;
			tried++; if (d < 8) hidle(d < 4 ? d : 300 * (d - 3)); ST(status | 1); hidle(d & 1 || d >= 8 ? 1 : 3000); ST(status & ~1u); hidle(200000);
			int k = 0; while (U->eng == 7 && k < 200000) { hidle(1); k++; } if (k == 200000) lost = 1;
			k = 0; while (A->eng == 7 && k < 200000) { hidle(1); k++; }
			if (k == 200000) { ok = false; printf("FAIL the port's disks stand still after a reset\n"); break; }
		}
		printf("resets inside a disk write: %d%s\n", tried, lost ? ", then upstream's disks and tapes stood still and the port's went on" : "");
		if (raw ? !lost : tried < 12) { ok = false; printf("FAIL coverage: %s\n", raw ? "upstream's disks did not stand still" : "too few resets"); }
	};
	auto expander_resets = [&]() {  // at each clock of an access to the expander
		int tried = 0;
		for (int d = 0; d < 48; d++) {  // the first 24 in the lower window, where the CPU's address 0 of a reset lies
			int lim = 30000000; while ((d < 24 ? U->hit >> 7 & 1 : (U->hit >> 6 & 3) == 3) && --lim) hidle(1);
			if (!lim) break;
			tried++; hidle(d < 24 ? d / 2 : d); ST(status | 1); hidle(1 + d % 5); ST(status & ~1u); hidle(3000);
		}
		printf("resets inside an access to the expander: %d\n", tried); if (tried < 48) { ok = false; printf("FAIL coverage: too few resets\n"); }
	};
	if (uart) BOTH(umode, 0);       // FujiNet has served its turn, and the program waits long for a gateway like this one
	ST(status & ~(1u << 12)); hidle(100000); reset();   // SmartWRITER
	disk_resets(); if (!raw) expander_resets();
	sound_resets();
	if (raw) { printf(ok ? "PASS\n" : "FAIL\n"); return !ok; }
	if (bad) ok = false;
	// The one case that is not the same (de25/NOTES.md, "The memory map after a reset"): Mode changed with a cartridge loaded
	off = true; ST(status & ~(1u << 12)); idle(100); send(1, Bytes(64)); idle(100); int m0 = A->map; ST(status | 1u << 12); idle(2000); int m1 = A->map; ST(status & ~(1u << 12)); idle(2);
	int m2 = A->map; printf("map after a cartridge, Console, Computer: port %x %x %x, upstream's last %x\n", m0, m1, m2, U->map);
	if (m0 != 15 || m1 != 15 || m2 != 0) { ok = false; printf("FAIL the port's map after a Mode change\n"); }
	printf("seed %u%s: %llu clocks, %d differences\ncoverage:", seed, argc > 4 ? argv[4] : "", n, bad);
	for (auto &c : cov) printf(" %s=%llu", c.first.c_str(), c.second);
	const char *nm[5] = {"vga", "snd", "pix", "mem", "din"}; for (int i = 0; i < 5; i++) printf(" %s_moved=%x", nm[i], seen0[i] & seen1[i]);
	printf("\n");
	auto need = [&](const char *k, u64 m) { if (cov[k] < m) { ok = false; printf("FAIL coverage: %s %llu, wanted %llu\n", k, cov[k], m); } };
	u64 m = want / 20000000;
	for (const char *k : {"ay_read", "psg", "vdp_write", "cart", "ram", "upper_ram", "exp_upper", "exp_lower"}) need(k, 20 * m);
	for (const char *k : {"disk_rd", "disk_wr", "tape_rd", "tape_wr", "eos", "exp_wait"}) need(k, m);
	need("frames", want / 1600000); need("nmi", want / 3000000); need("int", m); need("cart_wait", 5 * m); need("dma_wr", 5000 * m); need("printed", m); if (uart) need("serial_edges", 100 * m);
	if (want >= 100000000) { need("flash_busy_clk", 1000); need("resets", 1); need("disk_bytes_changed", 1000); }
	if ((seen0[4] & seen1[4]) != 0xff || (seen0[1] & seen1[1] & 0x7ffe) < 0x3ffe) { ok = false; printf("FAIL coverage: the data bus or the sound did not move enough\n"); }
	printf(ok ? "PASS\n" : "FAIL\n"); return !ok;
}
