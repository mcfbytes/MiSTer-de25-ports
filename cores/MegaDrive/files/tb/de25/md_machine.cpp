// SPDX-License-Identifier: GPL-3.0-or-later
// Runs tb/de25/md_machine_tb.sv: "trace N cpu dma z80 jitter" prints a hash of every event with its clock, "seq FILE" writes
// or (with a hold period) compares the events without their clocks. See md_machine.sh.
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
int main(int c, char **v) {
	Vtb t; long n = atol(v[1]); t.lat_cpu = atoi(v[2]); t.lat_dma = atoi(v[3]); t.lat_z80 = atoi(v[4]); t.jitter = atoi(v[5]);
	const char *file = c > 6 ? v[6] : nullptr; long period = c > 7 ? atol(v[7]) : 0;
	unsigned long long h[3] = {14695981039346656037ull, 14695981039346656037ull, 14695981039346656037ull};
	std::vector<unsigned> seq[3]; long reads[3] = {0}, holds = 0, tmax = 0, tsum = 0, t0 = 0, used = 0, next = 1900000, rel = 0, gave = 0;
	unsigned rnd = 12345; t.hold = 0;
	for (long i = 0; i < n; i++) {
		t.rst = i < 400000;
		if (period) {
			if (!t.hold && i == next) { t.hold = 1; t0 = i; rel = 0; holds++; }
			else if (t.hold && t.stopped && !rel) { long d = i - t0; tsum += d; if (d > tmax) tmax = d; rel = i + 600; }
			else if (t.hold && rel && i == rel) { t.hold = 0; rnd = rnd * 1103515245 + 12345; next = i + period / 2 + (rnd >> 8) % period; }
			else if (t.hold && !rel && i - t0 > 4000000) { gave++; t.hold = 0; next = i + period; }
			if (t.hold && rel && t.busy_bus) used++;
		}
		t.clk = 1; t.eval(); t.clk = 0; t.eval();
		unsigned e[3] = {t.ev_ram, t.ev_z80, t.ev_vram};
		for (int k = 0; k < 3; k++) if (t.ev >> k & 1) { h[k] = ((h[k] ^ e[k]) * 1099511628211ull ^ (unsigned long long)i) * 1099511628211ull; seq[k].push_back(e[k]); }
		if (t.rise) reads[t.risecls]++;
	}
	if (!period) printf("ram %zu %016llx z80 %zu %016llx vram %zu %016llx reads cpu %ld dma %ld z80 %ld rows taken after a write %u\n", seq[0].size(), h[0],
		seq[1].size(), h[1], seq[2].size(), h[2], reads[0], reads[1], reads[2], t.vram_clash);
	if (file && !period) { FILE *f = fopen(file, "wb"); for (int k = 0; k < 3; k++) { unsigned z = seq[k].size(); fwrite(&z, 4, 1, f); fwrite(seq[k].data(), 4, z, f); } fclose(f); }
	if (period) {
		FILE *f = fopen(file, "rb"); int bad = gave != 0 || used != 0 || holds < 5;
		printf("%ld holds, the bus given up after %ld clocks on average, %ld at most; %ld never, %ld clocks of bus use while stopped;", holds, holds ? tsum / holds : 0, tmax, gave, used);
		for (int k = 0; k < 3; k++) {
			unsigned z; if (fread(&z, 4, 1, f) != 1) return 1; std::vector<unsigned> r(z); if (fread(r.data(), 4, z, f) != z) return 1;
			size_t m = seq[k].size() < z ? seq[k].size() : z, j = 0; while (j < m && r[j] == seq[k][j]) j++;
			printf(" %s %zu of %u%s", k == 0 ? "ram" : k == 1 ? "z80" : "vram", m, z, j == m ? " the same" : ""); if (j != m) { printf(" DIFFERS at %zu", j); bad = 1; }
			if (m < z / 2) { printf(" (too few)"); bad = 1; }
		}
		printf("\n%s\n", bad ? "FAIL" : "same");
	}
	return 0;
}
