// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/coco_lock.sh: upstream's machine (Vup) and the port's (Va5) on the same clocks and the same host, compared
// after every clock edge. usage: lock ROMDIR SEED MACHINE(0..2) MCLOCKS [adc]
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
static u64 n = 0, t = 0, t50 = 0; static int hi50 = 0, bad = 0;
static std::mt19937 rg;
static unsigned R(unsigned m) { return rg() % m; }
#define BOTH(f, v) do { const auto v_ = (v); U->f = v_; A->f = v_; } while (0)
static std::map<std::string, u64> cov;
static u64 tape_at = 0, tol_at = 0, tol = 0, lba_kept = 0;
static uint32_t lba_at[5]; static int open_[5];
static bool dragon = false, adc_on = false, garbage = false;
static int sl = -1, st = 0, sw = 0;
static int last_rd = 0; static bool stale = true; static uint32_t ff_last = 0;

static void differ(const char *what, u64 u, u64 a) {
	if (bad++ < 12) printf("DIFF clock %llu %s: upstream %llx, port %llx (addr %04x)\n", n, what, u, a, U->cpu & 0xffff);
	if (bad == 12) printf("...\n");
}
static uint32_t seen0[4], seen1[4];
static void compare(int edge) {
#define EQ(f) if (U->f != A->f) differ(#f, U->f, A->f)
	EQ(cpu); EQ(pia); EQ(cass); EQ(ask);
	// with undefined read-during-write the CPU's data input may differ in a write cycle, up to the next cycle's read
	if (!garbage || ((U->ff40 >> 10 & 1) && (U->cpu >> 29 & 1))) EQ(din); EQ(ctl); EQ(rd); EQ(wr); EQ(snd);
	if ((U->tape >> 24) != (A->tape >> 24) || (U->tape & 0x1ffffff) != (A->tape & 0x1ffffff)) differ("tape", U->tape, A->tape);
	if (U->ff40 != A->ff40) differ("ff40", U->ff40, A->ff40);
	// The byte fetched from the tape image is a few clocks early or late, and between the load of a tape and its first
	// fetch each side holds an old byte of its own. Only the meter in the picture shows it in that time.
	if ((U->tape >> 28 & 1) && !last_rd) { tape_at = n; stale = false; cov["tape_fetch"]++; }
	last_rd = U->tape >> 28 & 1;
	bool off = U->tbyte != A->tbyte;
	if (off && !stale && n - tape_at >= 16) differ("tape byte", U->tbyte, A->tbyte);
	if (U->pix != A->pix) { if (off) { tol_at = n; tol++; } else differ("pix", U->pix, A->pix); }
	if (U->vga != A->vga && !(tol && n - tol_at < 40000)) differ("vga", U->vga, A->vga);
	if (!edge) return;
	for (int i = 0; i < 5; i++) {
		int req = (U->rd | U->wr) >> i & 1;
		if (req && !open_[i]) { cov[i == 4 ? "cass_wr" : (U->wr >> i & 1) ? "disk_wr" : "disk_rd"]++; }
		// upstream's number moves with the side bit while a request is open (upstream fault). The port's is upstream's, or
		// the one upstream had when the controller last asked
		uint32_t was = lba_at[i];   // the port's register is one clock behind
		if ((req && !open_[i]) || (i < 4 && U->ask >> i & 1)) lba_at[i] = U->lba[i];
		static int pa[5]; int as = i < 4 && U->ask >> i & 1; if (as && !pa[i]) { cov["asks"]++; if (open_[i] && req) cov["asks_while_open"]++; } pa[i] = as;
		if (req && U->lba[i] != A->lba[i]) { if (A->lba[i] == lba_at[i] || A->lba[i] == was) lba_kept++; else differ("lba", U->lba[i], A->lba[i]); }
		open_[i] = req;
	}
	if ((U->ctl >> 11 & 1) && (U->cpu >> 31 & 1)) {
		unsigned ad = U->cpu & 0xffff, rw = U->cpu >> 29 & 1;
		static unsigned last = 0; static u64 r4 = 0; (void)r4;
		if (ad != last) { char b[32]; sprintf(b, "%s_%c", ad < 0x8000 ? "ram" : ad < 0xc000 ? "rom" : ad < 0xff00 ? "cart" : ad < 0xff20 ? "pia0" : ad < 0xff40 ? "pia1" : ad < 0xff60 ? "fdc" : ad < 0xffe0 ? "sam" : "vec", rw ? 'r' : 'w'); cov[b]++; }
		last = ad;
	}
	uint32_t s[4] = {U->vga & 0x0fffffff, (uint32_t)U->snd, U->ctl, U->pix};
	for (int i = 0; i < 4; i++) { seen1[i] |= s[i]; seen0[i] |= ~s[i]; }
	if (U->ctl >> 9 & 1) cov["nmi_clk"]++;
	if (U->ctl >> 10 & 1) cov["halt_clk"]++;
	if (U->cass >> 31) { cov["cass_in"]++; }
	if (U->ctl >> 8 & 1) cov["irq_clk"]++;
	static uint32_t pv = 0; if ((pv ^ U->pix) >> 27 & U->pix >> 27 & 1) cov["frames"]++; pv = U->pix;
	static int pt = 0; int now = U->snd >> 33 & 1; if (now != pt) cov["tape_bits"]++; pt = now;
	static uint32_t pf = 0; if (U->ff40 != pf) cov["ff40"]++; pf = U->ff40;
}
static void eval() { U->eval(); A->eval(); }
static unsigned adc_next = 0;
static u64 clr_status_at = 0;
static void clock1() {   // one period of clk (17460 ps), with the 50 MHz clock's edges where they fall
	for (int e = 1; e >= 0; e--) {
		u64 to = t + 8730;
		while (t50 + 10000 <= to) {
			t50 += 10000; hi50 ^= 1; BOTH(clk50, hi50); eval();
			if (adc_on && !hi50 && ++adc_next >= 60) { adc_next = 0; static int lvl = 2000; if (!R(40)) lvl = R(4096); int v = lvl + (int)R(300) - 150; BOTH(adc, v < 0 ? 0 : v > 4095 ? 4095 : v); BOTH(adc_sync, !U->adc_sync); }
		}
		t = to; BOTH(clk, e); eval();
		if (n > 300) compare(e);
	}
	n++;
	if (bad > 200) { printf("FAIL too many differences\n"); exit(1); }
}
static void idle(int k) { while (k--) clock1(); }
static Bytes load(const std::string &f) {
	Bytes b; FILE *h = fopen(f.c_str(), "rb"); if (!h) { printf("no %s\n", f.c_str()); exit(2); }
	int c; while ((c = fgetc(h)) != EOF) b.push_back(c); fclose(h); return b;
}
static Bytes disk[4];
static void send(int index, const Bytes &b, int gap) {
	BOTH(dl_index, index); BOTH(dl, 1); idle(20);
	for (size_t i = 0; i < b.size(); i++) { BOTH(dl_addr, i); BOTH(dl_data, b[i]); BOTH(dl_wr, 1); clock1(); BOTH(dl_wr, 0); idle(gap); }
	BOTH(dl_addr, b.size()); idle(20); BOTH(dl, 0); idle(20);
}
// the host's side of the sector slots: one block at a time, a random answer time
static unsigned sc = 0; static uint32_t sb = 0; static Bytes tapeout;
static void host() {
	if (st == 0) {
		int q = U->rd | U->wr; if (!q) return;
		int i = R(5); while (!(q >> i & 1)) i = (i + 1) % 5;
		sl = i; st = 1; sc = 100 + R(R(3) ? 1500 : dragon ? 200000 : 40000);
	} else if (st == 1) {
		if (sc--) return;
		if (!((U->rd | U->wr) >> sl & 1)) { st = 0; return; }
		sw = U->wr >> sl & 1; sb = U->lba[sl]; if (U->lba[sl] != A->lba[sl]) sb = A->lba[sl];
		if (sw && (U->rd >> sl & 1)) cov["rd_and_wr"]++;
		BOTH(ack, 1 << sl); BOTH(ba, 0); st = 2; sc = 0;
	} else if (st == 2) {
		unsigned k = sc++; if (k < 60) return; k -= 60; unsigned by = k >> 2, ph = k & 3;
		if (by == 512) { st = 3; sc = 60 + R(200); return; }
		Bytes *d = sl < 4 ? &disk[sl] : 0; size_t p = (size_t)sb * 512 + by;
		if (sw) {
			if (ph == 0) BOTH(ba, by);
			if (ph == 3) {
				if (U->bq[sl] != A->bq[sl]) differ("written byte", U->bq[sl], A->bq[sl]);
				if (d) { if (p < d->size()) (*d)[p] = U->bq[sl]; } else tapeout.push_back(U->bq[sl]);
			}
		} else {
			if (ph == 0) { BOTH(ba, by); BOTH(bd, d && p < d->size() ? (*d)[p] : 0); BOTH(bw, 1); }
			if (ph == 1) BOTH(bw, 0);
		}
	} else if (st == 3) { if (sc--) return; BOTH(ack, 0); st = 4; sc = 80; }
	else { if (sc--) return; st = 0; }
}
static void hidle(u64 k) { while (k--) { host(); clock1(); } }
int main(int argc, char **argv) {
	std::string dir = argv[1]; unsigned seed = atoi(argv[2]); int mach = atoi(argv[3]); u64 want = strtoull(argv[4], 0, 10) * 1000000ull;
	dragon = mach > 0; adc_on = argc > 5 && !strcmp(argv[5], "adc"); garbage = argc > 5 && !strcmp(argv[5], "garbage"); rg.seed(seed * 1000 + mach);
	cu.randReset(0); ca.randReset(0); U = new Vup(&cu); A = new Va5(&ca);
	uint32_t status = (mach << 8) | 1u << 28 | (mach == 0 ? 0 : 1u << 14) | (R(2) << 14);
#define ST(v) do { status = (v); BOTH(status, status); } while (0)
	ST(status); BOTH(rst, 1); BOTH(buttons, 2); BOTH(joya1, 0); BOTH(joya2, 0); idle(200); BOTH(rst, 0); idle(20000);
	for (int i = 0; i < 4; i++) send(i << 6, load(dir + "/boot" + char('0' + i)), 2);
	Bytes tp = load(dir + "/tape"); send(2, tp, 40);
	send(1, load(dir + "/cart"), 2);
	for (int i = 0; i < 1024; i++) { BOTH(gaddr, i); BOTH(gval, (i ^ 0x15) & 255); BOTH(gwr, 1); clock1(); BOTH(gwr, 0); clock1(); }
	BOTH(gen, 1);
	for (int i = 0; i < 4; i++) {
		disk[i] = load(dir + "/disk" + char('0' + i)); BOTH(size, disk[i].size()); BOTH(ro, i == 2 && R(2)); idle(4);
		BOTH(mounted, 1 << i); idle(40); BOTH(mounted, 0); idle(200);
	}
	hidle(6000000);   // drive 0 reads its whole image for the sector table
	BOTH(buttons, 0); hidle(1000);
	int phase = 0; u64 start = n;
	while (n - start < want) {
		hidle(20000 + R(60000));
		unsigned e = R(24);
		static const int keys[] = {0x1c, 0x32, 0x21, 0x5a, 0x29, 0x16, 0x1e, 0x12, 0x59, 0x14, 0x66, 0x76, 0x15, 0x45, 0x4a, 0x75, 0x72, 0x6b, 0x74};
		if (e < 6) { static int tg = 0; tg ^= 1; int k = keys[R(19)]; BOTH(ps2_key, tg << 10 | R(2) << 9 | (k >= 0x6b && k <= 0x75) << 8 | k); }
		else if (e < 8) { BOTH(joy1, R(64)); BOTH(joy2, R(64)); }
		else if (e < 11) { BOTH(joya1, R(65536)); BOTH(joya2, R(65536)); }
		else if (e < 12) ST(status ^ 1u << 7);
		else if (e < 13) ST(status ^ 1u << (2 + R(3)));
		else if (e < 14) ST(status ^ 1u << (R(2) ? 21 : 10));
		else if (e < 15) ST(status ^ 1u << 22);
		else if (e < 16) ST(status ^ 1u << 11);
		else if (e < 17) ST(status ^ 1u << 13);
		else if (e < 18) ST((status & ~(7u << 15)) | R(6) << 15);
		else if (e < 19) ST(status ^ 1u << 26);
		else if (e < 20 && !R(3)) { ST(status | 1u << 27); hidle(3000); ST(status & ~(1u << 27)); cov["rewind"]++; }
		else if (e < 21 && adc_on) ST(status ^ 1u << 12);
		else if (e < 22 && !R(4)) { ST(status & ~(1u << 28)); hidle(3000); ST(status | 1u << 28); }
		// resets of every kind, a new cartridge and a new tape, once each
		u64 at = (n - start) * 6 / want;
		if ((int)at > phase) {
			phase = at;
			if (phase == 1) { ST(status ^ 1u << 14); hidle(2000); }
			if (phase == 2) { ST(status | 1); hidle(3000); ST(status & ~1u); }
			if (phase == 3) { BOTH(buttons, 2); hidle(200); Bytes c = load(dir + "/cart"); for (auto &x : c) x ^= 0x5a; send(1, c, 2); BOTH(buttons, 0); }
			if (phase == 4) { ST(status ^ 1u << 23); hidle(2000); }
			if (phase == 5) { ST((status ^ 1u << 14) | 1); hidle(60000);
				// with the motor off: upstream answers a tape read during a download from the download's address, the port from the tape's
				for (auto &x : tp) if (x != 0x55 && x != 0x3c) x ^= 1;
				stale = true; send(2, tp, 40); ST(status & ~1u); }
		}
	}
	printf("machine %d seed %u%s: %llu clocks, %d differences, %llu half clocks of meter tolerance, %llu clocks of a held block address\ncoverage:", mach, seed, adc_on ? " adc" : "", n, bad, tol, lba_kept);
	for (auto &c : cov) printf(" %s=%llu", c.first.c_str(), c.second);
	const char *nm[4] = {"vga", "snd", "ctl", "pix"}; for (int i = 0; i < 4; i++) printf(" %s_moved=%x", nm[i], seen0[i] & seen1[i]);
	size_t lead = 0; for (auto b : tapeout) lead += b == 0x55; printf(" cass_bytes=%zu (55: %zu)\n", tapeout.size(), lead);
	bool ok = !bad;
	auto need = [&](const char *k, u64 m) { if (cov[k] < m) { ok = false; printf("FAIL coverage: %s %llu, wanted %llu\n", k, cov[k], m); } };
	u64 m = want / 20000000 + 1;
	need("frames", want / 1100000); need("ram_w", 20 * m); need("rom_r", 20 * m); need("cart_r", 5 * m); need("pia0_r", m); need("pia1_w", m); need("sam_w", m); need("fdc_r", 100 * m);
	need("disk_rd", 2 * m); need("disk_wr", m); need("tape_fetch", m); need("tape_bits", 10); need("irq_clk", m); need("ff40", 4 * m); need("cass_wr", 1); if (want >= 200000000) need("asks_while_open", 2);
	if (!mach) { need("nmi_clk", m); need("halt_clk", 1000 * m); }
	printf(ok ? "PASS\n" : "FAIL\n"); return !ok;
}
