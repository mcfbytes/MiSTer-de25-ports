// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/svi_lock.sh: upstream's machine (Vup) and the port's (Va5) on one clock with one host, compared after every clock.
// usage: lock ROMDIR SEED MCLOCKS [adc]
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
static u64 n = 0; static int bad = 0;
static std::mt19937 rg;
static unsigned R(unsigned m) { return rg() % m; }
#define BOTH(f, v) do { const auto v_ = (v); U->f = v_; A->f = v_; } while (0)
static std::map<std::string, u64> cov;
static uint32_t lba_at[3]; static int open_[3]; static u64 lba_kept = 0;
static uint32_t status = 0;
static std::vector<uint32_t> trail;   // the last opcode fetches
static uint32_t seen0[8], seen1[8];

static void differ(const char *what, u64 u, u64 a) {
	if (bad++ < 16) printf("DIFF clock %llu %s: upstream %llx, port %llx (cpu %08x)\n", n, what, u, a, U->cpu);
}
static void compare() {
	static uint32_t pcpu = 0, prgb = 0, ptape = 0;
#define EQ(f) if (U->f != A->f) differ(#f, U->f, A->f)
	if ((U->cpu & ~pcpu) >> 31) { cov["resets"]++; }
	EQ(cpu); EQ(bus); EQ(mem); EQ(vram); EQ(snd); EQ(leds); EQ(rd); EQ(wr); EQ(tape); EQ(misc); EQ(dl_wait); EQ(ar); EQ(rgb); EQ(vga);
	for (int i = 0; i < 3; i++) {
		int req = (U->rd | U->wr) >> i & 1;
		if (req && !open_[i]) { lba_at[i] = U->lba[i]; cov[i == 2 ? "tape_wr" : (U->wr >> i & 1) ? "disk_wr" : "disk_rd"]++; }
		// upstream's number moves with the side latch while a request is open (upstream fault); the port's is the one asked for
		if (req && A->lba[i] != lba_at[i]) differ("lba (upstream: when it was asked for)", lba_at[i], A->lba[i]);
		if (req && U->lba[i] != A->lba[i]) lba_kept++;
		open_[i] = req;
	}
	uint32_t c = U->cpu;
	bool wr_edge = !(c >> 24 & 1) && (pcpu >> 24 & 1), rd_edge = !(c >> 25 & 1) && (pcpu >> 25 & 1);
	if ((wr_edge || rd_edge) && !(c >> 31)) {
		char b[40]; unsigned ad = c & 0xffff;
		if (!(c >> 27 & 1)) { if (c >> 28 & 1) { sprintf(b, "io%02x_%c", ad & 0xf0 ? ad & ((ad & 0xf0) == 0x80 || (ad & 0xf0) == 0x90 ? 0xfc : 0xff) : 0, wr_edge ? 'w' : 'r'); cov[b]++; } }
		else if (!(c >> 26 & 1)) { unsigned bk = U->mem >> 16 & 3; sprintf(b, "bank%u%c_%c", bk, ad & 0x8000 ? 'h' : 'l', wr_edge ? 'w' : 'r'); cov[b]++;
			if (U->misc >> 30 & 1) cov["m806_ram"]++; if (rd_edge && (U->mem >> 29 & 1) && bk == 1) cov["mega_r"]++; }
	}
	if (!(U->rgb >> 27 & 1) && (prgb >> 27 & 1)) cov["lines"]++;
	if (!(U->rgb >> 26 & 1) && (prgb >> 26 & 1)) cov["frames"]++;
	if (U->rgb >> 30 & 1 && (U->misc >> 29 & 1)) cov["dots80"]++;
	if ((U->tape ^ ptape) >> 30 & 1) cov["tape_edges"]++;
	if ((U->tape ^ ptape) >> 25 & 1) cov["cas_out"]++;
	if (U->tape >> 26 & 1) cov["turbo"]++;
	if (U->misc >> 24 & 1) cov["rec_clk"]++;
	if (U->misc >> 22 & 1) cov["hint_clk"]++;
	if (U->misc >> 16 & 1) cov["mega_fetch"]++;
	if (U->misc >> 31) cov["m806_wait"]++;
	static bool was = false; bool vb = U->rgb >> 28 & 1; if (vb != was) cov["vblank"]++; was = vb;
	uint32_t s[8] = {U->rgb, U->vga, U->snd, U->misc, U->tape, U->leds, U->bus, U->ar};
	for (int i = 0; i < 8; i++) { seen1[i] |= s[i]; seen0[i] |= ~s[i]; }
	if (rd_edge && !(c >> 26 & 1) && !(c >> 28 & 1)) {   // an opcode fetch: outside of the program's own code it has run wild
		unsigned ad = c & 0xffff; trail.push_back(ad); if (trail.size() > 4000) trail.erase(trail.begin(), trail.begin() + 2000);
		if (ad >= 0x2000 && (ad >> 8) != 0xd0) {
			printf("FAIL the program left its code at clock %llu, PSG port B %02x:", n, U->bus >> 24);
			for (size_t i = trail.size() > 300 ? trail.size() - 300 : 0; i < trail.size(); i++) printf(" %04x", trail[i]);
			printf("\n"); exit(1);
		}
	}
	pcpu = c; prgb = U->rgb; ptape = U->tape;
}
static bool adc_on = false;
static void clock1() {
	if (adc_on) { static int lv = 0; if (!R(9000)) lv ^= 1; BOTH(adc, lv); }
	BOTH(clk, 1); U->eval(); A->eval();
	if (n > 300) compare();
	BOTH(clk, 0); U->eval(); A->eval();
	n++;
	if (bad > 200) { printf("FAIL too many differences\n"); exit(1); }
}
static void idle(int k) { while (k--) clock1(); }
static Bytes load(const std::string &f) {
	Bytes b; FILE *h = fopen(f.c_str(), "rb"); if (!h) { printf("no %s\n", f.c_str()); exit(2); }
	int c; while ((c = fgetc(h)) != EOF) b.push_back(c); fclose(h); return b;
}
static Bytes disk[2], tapeout;
// the host's side of the sector slots: one block at a time, a random answer time
static int sl = 0, st = 0, sw = 0; static unsigned sc = 0; static uint32_t sb = 0;
static void host() {
	if (st == 0) {
		int q = U->rd | U->wr; if (!q) return;
		sl = R(3); while (!(q >> sl & 1)) sl = (sl + 1) % 3;
		st = 1; sc = 100 + R(R(3) ? 1500 : 120000);
	} else if (st == 1) {
		if (sc--) return;
		if (!((U->rd | U->wr) >> sl & 1)) { st = 0; return; }
		sw = U->wr >> sl & 1; sb = A->lba[sl];
		BOTH(ack, 1 << sl); BOTH(ba, 0); st = 2; sc = 0;
	} else if (st == 2) {
		unsigned k = sc++; if (k < 60) return; k -= 60; unsigned by = k >> 2, ph = k & 3;
		if (by == 512) { st = 3; sc = 60 + R(200); return; }
		Bytes *d = sl < 2 ? &disk[sl] : &tapeout; size_t p = (size_t)sb * 512 + by;
		if (sw) {
			if (ph == 0) BOTH(ba, by);
			if (ph == 3) {
				if (U->bq[sl] != A->bq[sl]) differ("written byte", U->bq[sl], A->bq[sl]);
				if (p < d->size()) (*d)[p] = U->bq[sl];
			}
		} else {
			if (ph == 0) { BOTH(ba, by); BOTH(bd, p < d->size() ? (*d)[p] : 0); BOTH(bw, 1); }
			if (ph == 1) BOTH(bw, 0);
		}
	} else if (st == 3) { if (sc--) return; BOTH(ack, 0); st = 4; sc = 80; }
	else { if (sc--) return; st = 0; }
}
static void run(u64 k) { while (k--) { host(); clock1(); } }
static void send(int index, const Bytes &b) {   // as the OCRAM lane: a byte every 7 clocks, held by ioctl_wait
	for (int g = 0; (U->misc >> 18 & 1 || U->misc >> 17 & 1 || U->dl_wait) && g < 3; g++) run(20);
	BOTH(dl_index, index); BOTH(dl_addr, 0x7ffffff); BOTH(dl, 1); run(45);
	for (size_t i = 0; i < b.size(); i++) {
		BOTH(dl_addr, i); BOTH(dl_data, b[i]); BOTH(dl_wr, 1); run(1); BOTH(dl_wr, 0); run(2);
		int k = 0; for (int g = 0; k < 4 && g < 2000; g++) { k = U->dl_wait ? 0 : k + 1; run(1); }
	}
	run(20); BOTH(dl, 0); run(20);
}
static void set(uint32_t v) { status = v; BOTH(status, v); }
static void mount(int i, uint32_t size, int ro) { BOTH(size, (u64)size); BOTH(ro, ro); run(4); BOTH(mounted, 1 << i); run(40); BOTH(mounted, 0); run(200); }
static uint32_t settings() {   // 6, 20 to 24: taken at the reset. Mostly the disk and the 80-column card are in
	return R(2) << 6 | R(2) << 20 | (!R(3)) << 21 | (!R(3)) << 22 | (!R(5)) << 23 | (!R(5)) << 24;
}
int main(int argc, char **argv) {
	std::string dir = argv[1]; unsigned seed = atoi(argv[2]); u64 want = strtoull(argv[3], 0, 10) * 1000000ull;
	adc_on = argc > 4 && !strcmp(argv[4], "adc"); rg.seed(seed);
	cu.randReset(0); ca.randReset(0); U = new Vup(&cu); A = new Va5(&ca);
	const uint32_t RST = 0x01f00040;
	set(settings()); BOTH(rst, 1); BOTH(buttons, 0); idle(200); BOTH(rst, 0); idle(300);
	Bytes cart = load(dir + "/cart"), mega = load(dir + "/mega"), tp = load(dir + "/tape");
	disk[0] = load(dir + "/diska"); disk[1] = load(dir + "/diskb"); tapeout.assign(65536, 0xe5);
	send(0x00, load(dir + "/rom")); send(0x40, load(dir + "/chars")); send(0x02, tp); send(0x01, cart);
	mount(0, disk[0].size(), 0); mount(1, disk[1].size(), R(4) == 0); mount(2, tapeout.size(), 0);
	u64 start = n; int phase = 0; const int PH = want > 96000000 ? want / 8000000 : 12;
	while (n - start < want) {
		run(20000 + R(80000));
		unsigned e = R(30);
		static const int keys[] = {0x1c, 0x32, 0x21, 0x5a, 0x29, 0x16, 0x1e, 0x12, 0x59, 0x14, 0x66, 0x76, 0x15, 0x45, 0x4a, 0x4c, 0x0c, 0x03, 0x75, 0x72, 0x6b, 0x74};
		if (e < 8) { static int tg = 0; tg ^= 1; int k = R(22); BOTH(ps2_key, tg << 10 | R(2) << 9 | (k >= 18) << 8 | keys[k]); }
		else if (e < 12) { BOTH(joy0, R(32)); BOTH(joy1, R(32)); }
		else if (e < 13) set(status ^ 1u << 3);
		else if (e < 14) set((status & ~(7u << 7)) | R(6) << 7);
		else if (e < 15) set((status & ~(3u << 10)) | R(4) << 10);
		else if (e < 16) set((status & ~6u) | R(4) << 1);
		else if (e < 18) set(status ^ 1u << 16);
		else if (e < 19) set(status ^ 1u << 17);
		else if (e < 20) set(status ^ 1u << 19);
		else if (e < 22) set((status & ~(3u << 25)) | R(4) << 25);
		else if (e < 23 && !R(20)) { set(status | 1u << 13); run(3000); set(status & ~(1u << 13)); cov["rewind"]++; }
		else if (e < 24 && adc_on) set(status ^ 1u << 15);
		else if (e < 25) { int k = R(6); set(R(3) ? status ^ 1u << (k ? 19 + k : 6) : (status & ~RST) | settings()); }   // "Changes pending"
		// a reset of each kind, cartridges and tapes, spread over the run
		int at = (n - start) * PH / want;
		if (at > phase) {
			phase = at; if (at % 2) set((status & ~RST) | settings());
			switch (at % 6) {
			case 1: send(0x01, mega); cov["mega_in"]++; break;
			case 2: set(status | 1); run(3000); set(status & ~1u); break;
			case 3: BOTH(buttons, 2); run(500); BOTH(buttons, 0); break;
			case 4: for (auto &x : tp) if (x != 0x55 && x != 0x7f) x ^= 0x11; send(0x02, tp); break;
			case 5: set(status | 1u << 18); run(3000); set(status & ~(1u << 18)); cov["eject"]++; break;
			case 0: send(0x41, cart); mount(1, disk[1].size(), 0); break;
			}
		}
	}
	size_t rec = 0; for (auto b : tapeout) rec += b != 0xe5;
	printf("seed %u%s: %llu clocks, %d differences, %llu clocks of a held block address, %zu bytes on the saved tape\ncoverage:", seed, adc_on ? " adc" : "", n, bad, lba_kept, rec);
	for (auto &c : cov) printf(" %s=%llu", c.first.c_str(), c.second);
	const char *nm[8] = {"rgb", "vga", "snd", "misc", "tape", "leds", "bus", "ar"}; for (int i = 0; i < 8; i++) printf(" %s_moved=%x", nm[i], seen0[i] & seen1[i]);
	printf("\n");
	bool ok = !bad;
	auto need = [&](const char *k, u64 m) { if (cov[k] < m) { ok = false; printf("FAIL coverage: %s %llu, wanted %llu\n", k, cov[k], m); } };
	u64 m = want / 20000000 + 1;
	need("frames", want / 1200000); for (const char *k : {"bank0l_r", "bank0h_w", "bank1l_r", "bank2l_w", "bank2h_w", "bank3l_w", "bank3h_w", "bank1h_r",
		"io80_w", "io84_r", "io88_w", "io8c_w", "io90_r", "io94_w", "io98_r", "io50_w", "io51_r", "m806_ram", "m806_wait", "tape_edges"}) need(k, 3 * m);
	need("disk_rd", 3 * m); need("disk_wr", m); need("tape_wr", 1); need("dots80", m); need("turbo", m); need("mega_r", 1); need("resets", 4); need("rec_clk", 1);
	if (!lba_kept && want >= 100000000) { ok = false; printf("FAIL coverage: the side latch never moved under an open request\n"); }
	printf(ok ? "PASS\n" : "FAIL\n"); return !ok;
}
