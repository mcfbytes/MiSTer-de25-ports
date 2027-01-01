# Fitting a set of clocks

How to get from the clocks of a machine to PLL settings on the DE25-Nano, whose PLLs are integer ones. The results that this page uses are worked out in
[How close can an integer PLL get?](clock-math.md); "Proposition 3" and the like mean that page. This is a way to plan. A plan on paper is not a working core: the tool, the timing
and a board have the last word.

## In short

1. Write down the clocks that the machine really uses, not its crystal.
2. Put clocks that must keep their ratio on one PLL, and look for their common multiple.
3. Test whether it is exact. If it is not, look at other multiples, then at the two neighbours.
4. Give the one cascade to the clock where it pays most.
5. Make what is left with uneven ticks, or accept the error and write it down.

## 1. What to write down first

- **The clocks that the machine really uses.** A crystal is often divided before anything uses it. A crystal of 50.113 MHz behind a divider by 4 is a wish for 12.52825 MHz, and that is
  a much easier one (example 2).
- **Which clocks are whole divisions of one another.** For the PLL they are one clock, the fastest of them.
- **Which clocks must keep their ratio exactly.** Clocks that one crystal made in the machine, such as the processor's and the picture's, and the core's clock and its memory clock.
  They belong on one PLL.
- **Which clocks are unrelated,** because the machine has a crystal for each.
- **What the core can run at:** the range of its clock, and how many pulses a tick needs at least, for the processor's phases and for memory.
- **How many PLLs are free, and where a cascade can be.** On this board a core has four to five PLLs and one cascade. The cascade is either an extra PLL in front of the core's, or the core's
  own PLL in front of the PLL of a picture clock [1].

## 2. The problem

There are sets of clocks $S_1, \dots, S_n$; the clocks of one set keep their ratios. $F_i$ is the lowest common multiple of set $i$: the slowest clock of which each clock of the set is
a whole division. To choose:

- which sets share a PLL, with at most $P$ PLLs,
- for each PLL its $M$ and $N$, which give its VCO clock $V$,
- for each set a multiple $j_i$ and a counter $C_i$: the PLL makes $V/C_i$, and that stands for $j_i F_i$.

The error of every clock in set $i$ is then

$$e_i = \frac{V}{C_i j_i F_i} - 1$$

and the aim is the smallest possible value of the largest $w_i |e_i|$, with a weight $w_i$ for each set. The limits: $M$ up to 320; $N$ up to 5 from 50 MHz; $C_i$ up to 510; $V$ from
600 to 3,200 MHz; $j_i F_i$ in the core's range; $j_i$ at least the pulses that a tick needs; one cascade.

**Two kinds of error.** $e_i$ is an error of rate: the set runs too fast or too slow. $e_i - e_k$ is an error of ratio between two sets. It is zero when they share a PLL, whatever the
rate error is (Proposition 4). Where the machine made two clocks from one crystal, a ratio error changes how many processor cycles fit into a frame, and a program can count that. A rate
error alone looks to the program like another crystal.

**Weights.** These are our reasons, not measurements:

- The frame rate first. It is the rate that can be measured from outside, and the one that a display has to follow. 1 ppm is 0.2 frames an hour at 60 Hz.
- An exact ratio before a close rate, where the machine had one crystal for both clocks. The price is the common multiple, which is a higher clock with a larger error (section 4 of the other page).
- The rate of the processor or the sound alone last. Inside ±50 ppm it is within what two original machines differ, and 33 ppm is 0.06 cents in pitch.

## 3. The steps

**Step 1: write each common multiple as a fraction of 50 MHz,** $p/q$ in lowest terms. Use the exact value where there is one: the NTSC colour clock is 315/88 MHz, not 3.579545.

**Step 2: is it exact?** Let $n$ be the largest of 1, 2, 3, 4 and 5 that divides $q$. The clock is exact if, and only if, $p \le 64n$ (Proposition 3, for clocks from 6.3 MHz up).
For a set, each counter $C_i$ must also stay at 510 or below. If it is exact, the set is done.

**Step 3: is it in a hole?** The large errors are beside simple fractions $p_0/q_0$ of 50 MHz (Proposition 1). Take the distance $x$ of the clock from the nearest such fraction, as a fraction of
the clock. If $320 q_0 x$ is below 1, the clock is in the hole, and no single PLL comes closer than about the smaller of $x$ and $1/(320q_0) - x$.

<!-- holes -->
| $q_0$ | the holes are beside, MHz | and reach at least this far, ppm |
|---|---|---|
| 1 | 50, 100 | 3,125 |
| 2 | 25, 75 | 1,562 |
| 3 | 16.67, 33.33, 66.67, 83.33, 116.67 | 1,042 |
| 4 | 12.5, 37.5, 62.5, 87.5, 112.5 | 781 |
| 5 | 10, 20, 30, 40, 60, 70, 80, 90, 110, 120 | 625 |
<!-- end -->

Outside the holes, expect about half a ppm for each MHz of the clock in the median, and about four times that for one clock in ten (section 3 of the other page).

**Step 4: another multiple.** A multiple of a clock is never closer than the clock itself (Proposition 7). So look at the slowest clock that the set needs: its error is the best that any
multiple can have, and the multiples that reach it are those whose number of pulses divides its counter. More pulses for a tick, or a core that must be fast, take choices away. If the
clock to meet is the crystal's own rate, its multiples do not help.

**Step 5: the two neighbours.** One PLL has a nearest clock below the wish and one above. Take the nearer one, unless:

- another clock of the core is already off to one side and the ratio matters: the same side keeps $e_i - e_k$ small;
- the set is to get uneven ticks with one pulse for a tick (step 8): that needs the neighbour above.

**Step 6: the cascade.** There is one. Give it to the set with the largest weighted error among those that it can serve. With a free first PLL it brings a single set from tens of ppm
to about 0.01 ppm, and never leaves more than 5.3 ppm (section 5 of the other page). If the first PLL is the core's own, its clocks are fixed by the core, and the second PLL is an
ordinary one with another reference: search again with that clock as the reference. The result is usually far from 0.01 ppm (example 4).

**Step 7: more sets than PLLs.** Unrelated sets on one PLL are expensive: for two random clocks the median of the larger error is 522 ppm (section 4 of the other page). Before that, look
for a set that can be left to uneven ticks, for a mode that can go, or for a pair that sits well on a cascade from one of the core's clocks.

**Step 8: uneven ticks for what is left.** A rate inside the machine can be counted from any clock with a fractional enable, exactly on average and up to one pulse off at each tick
(Proposition 8). This changes the core's logic, not its PLL.

**Step 9: the tool and the board.** The framework's `pll-search.py` finds the final counters within its own rules [1]. Quartus may choose another VCO than the one planned; read the
counters in the fit report. Then timing, then a board.

## 4. A command for the search

`img/clock_math.py fit` does steps 1 to 7 for a list of sets and prints a plan. It uses the limits of the data sheets only.

<!-- fit --help -->
```text
$ python3 img/clock_math.py fit --help
clock_math.py fit [--core LO-HI] [--pulses J] [--plls P] [--ref MHZ] CLOCKS [CLOCKS ...]

A plan for a set of clocks from integer PLLs, within the limits of clock-math.md. It is for planning:
it knows nothing of PLL places, routes or timing, and Quartus has the last word on every setting.

CLOCKS    clocks in MHz that must keep their ratio exactly, with commas between them: one PLL for them.
          A clock is a number or a product: 50.113/4, 315/88*12. ":W" at the end gives the set a weight
          (1 if left out). The PLL makes j x their common multiple, and each clock is a whole division of that.
--core    the range that the PLL's clock may have, in MHz (10-120)
--pulses  the smallest j (1)
--plls    how many PLLs there are (as many as sets); with fewer, sets share a PLL, and the best way is searched
--ref     the PLLs' reference in MHz (50); a clock of another PLL here gives the second PLL of a cascade
```
<!-- end -->

In its tables "other side" is the nearest clock on the other side of the wish (step 5), and "two in a row" is a cascade with a free first PLL.

## 5. Examples

### Example 1: the NTSC family, exact

Many machines count from the NTSC colour clock, 315/88 MHz. Which of its multiples between 20 and 120 MHz can one PLL make?

<!-- fit --core 20-120 315/88 -->
```text
$ python3 img/clock_math.py fit --core 20-120 315/88
set 1: 3.57954545 MHz = 50 MHz x 63/880
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       6   21.4772727        exact  189 / 4 / 110            -             -
       8   28.6363636        exact  63 / 1 / 110             -             -
      10   35.7954545        exact  63 / 1 / 88              -             -
      11       39.375        exact  63 / 1 / 80              -             -
      12   42.9545455        exact  189 / 4 / 55             -             -
      15   53.6931818        exact  189 / 4 / 44             -             -
      16   57.2727273        exact  63 / 1 / 55              -             -
      20   71.5909091        exact  63 / 1 / 44              -             -
  (20 more multiples, none of them closer)
plan with 1 PLL, largest error 0:
  M 189 / N 4 (VCO 2362.5 MHz): set 1 at 21.4772727 MHz (C 110, 6 pulses), exact
```
<!-- end -->

The ratio is 63/880, and 880 has the factor 5. So every multiple whose lowest terms still have the factor 5 below and 320 or less on top is exact (step 2). The Super Nintendo's 21.477 MHz is 6 pulses,
the PC Engine's 42.95 MHz is 12, the Mega Drive's 53.69 MHz is 15.

### Example 2: the Namco NA-1, a crystal in a hole

The crystal has 50.113 MHz. Step 3: it is 2,260 ppm from 50 MHz, and $q_0 = 1$. The product $320 \times 0.00226$ is 0.72, so it is in the hole, and one PLL is at least about 865 ppm off.
Step 1 again, with the clock that the machine uses: according to MAME the processors run from a quarter of the crystal [2]. A 68000 core such as fx68k needs two pulses for a tick:

<!-- fit --pulses 2 50.113/4 -->
```text
$ python3 img/clock_math.py fit --pulses 2 50.113/4
set 1: 12.52825 MHz = 50 MHz x 50113/200000
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       2      25.0565       -12.78  223 / 5 / 89        +38.76        +0.002
       3     37.58475       +38.76  218 / 5 / 58        -81.17        +0.009
       4       50.113         +913  316 / 5 / 63        -2,255        +0.002  in the hole beside 50 MHz (1/1)
       5     62.64125       +38.76  109 / 3 / 29          -154        +0.020
       6      75.1695       +38.76  218 / 5 / 29          -109        +0.009
       7     87.69775       -62.06  228 / 5 / 26          +189        -0.023
       8      100.226         +964  311 / 5 / 31        -2,255        +0.009  in the hole beside 100 MHz (2/1)
       9    112.75425       -81.17  115 / 3 / 17          +209        -0.023
plan with 1 PLL, largest error 12.78 ppm:
  M 223 / N 5 (VCO 2230 MHz): set 1 at 25.0561798 MHz (C 89, 2 pulses), -12.78 ppm
the cascade pays most for set 1: two PLLs in a row reach +0.002 ppm (one PLL more, or a clock of the core as the reference: --ref)
```
<!-- end -->

Two pulses give -12.78 ppm from one PLL. The crystal's own rate is the row with 4 pulses. If the picture needs the crystal's full rate, only the cascade helps.

### Example 3: a fixed ratio, Irem M72 with the 57 Hz option

The DE10-Nano's core has 50 x 181/91 MHz and a third of it. The common multiple is the faster clock.

<!-- fit 50*181/91,50*181/273 -->
```text
$ python3 img/clock_math.py fit 50*181/91,50*181/273
set 1: 99.4505495, 33.1501832 MHz; common multiple 99.4505495 MHz = 50 MHz x 181/91
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       1   99.4505495       +60.05  183 / 4 / 23        -61.39         exact
plan with 1 PLL, largest error 60.05 ppm:
  M 183 / N 4 (VCO 2287.5 MHz): set 1 at 99.4565217 MHz (C 23), +60.05 ppm
the cascade pays most for set 1: two PLLs in a row reach it exactly (one PLL more, or a clock of the core as the reference: --ref)
```
<!-- end -->

Step 2: 91 has none of the factors 2 to 5, so $n = 1$, and 181 is above 64: not exact. The third alone would be exact (181/273, and 3 divides 273), but then the faster clock cannot
come from the same PLL. The port has the nearer neighbour, +60 ppm. A cascade would be exact on paper; it has not been built.

### Example 4: more clocks than PLLs, the Sharp X68000

The machine has four unrelated picture clocks, and the port has three PLLs for them.

<!-- fit --plls 3 69.55199 38.86363 50.35 75.24864 -->
```text
$ python3 img/clock_math.py fit --plls 3 69.55199 38.86363 50.35 75.24864
set 1: 69.55199 MHz = 50 MHz x 6955199/5000000
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       1     69.55199       -10.18  217 / 4 / 39        +51.26        +0.007
set 2: 38.86363 MHz = 50 MHz x 3886363/5000000
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       1     38.86363        +0.16  171 / 4 / 55        -73.86        -0.021
       2     77.72726        +0.16  171 / 5 / 22          -127         +0.16
       3    116.59089         -450  303 / 5 / 26          +650        -0.021  in the hole beside 116.667 MHz (7/3)
set 3: 50.35 MHz = 50 MHz x 1007/1000
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       1        50.35       +17.42  287 / 5 / 57        -55.17         exact
       2        100.7       -55.17  145 / 3 / 24          +142         exact
set 4: 75.24864 MHz = 50 MHz x 117576/78125
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       1     75.24864       +18.07  301 / 5 / 40          -140        -0.021
plan with 3 PLLs, largest error 405 ppm:
  M 217 / N 4 (VCO 2712.5 MHz): set 1 at 69.5512821 MHz (C 39), -10.18 ppm
  M 272 / N 5 (VCO 2720 MHz): set 2 at 38.8571429 MHz (C 70), -167 ppm; set 3 at 50.3703704 MHz (C 54), +405 ppm
  M 301 / N 5 (VCO 3010 MHz): set 4 at 75.25 MHz (C 40), +18.07 ppm
the largest error is on a shared PLL: a cascade for sets 2 and 3 together is not searched here
```
<!-- end -->

Each clock alone is within 18.1 ppm. On three PLLs from 50 MHz two of them have to share one, and the best pair is 405 ppm off. So the port does what step 7 says: the pair gets the
cascade, with one of the core's own clocks, 123.076923 MHz, as its reference:

<!-- fit --plls 1 --ref 123.076923 38.86363 50.35 -->
```text
$ python3 img/clock_math.py fit --plls 1 --ref 123.076923 38.86363 50.35
set 1: 38.86363 MHz = 123.076923 MHz x 38863630/123076923
  pulses   clock, MHz      one PLL  M / N / C       other side
       1     38.86363       +71.19  24 / 1 / 76           -124
       2     77.72726       +71.19  24 / 1 / 38           -134
       3    116.59089       +71.19  18 / 1 / 19           -196
set 2: 50.35 MHz = 123.076923 MHz x 50350000/123076923
  pulses   clock, MHz      one PLL  M / N / C       other side
       1        50.35        -6.95  279 / 11 / 62         +189
       2        100.7        -6.95  279 / 11 / 31         +324
plan with 1 PLL, largest error 71.19 ppm:
  M 18 / N 1 (VCO 2215.38461 MHz): set 1 at 38.8663967 MHz (C 57), +71.19 ppm; set 2 at 50.3496503 MHz (C 44), -6.95 ppm
```
<!-- end -->

That is the released setting, +71 and -7 ppm. The port's [notes](cores/X68000/files/de25/NOTES.md) name a closer pair, +40 and -38 ppm, from a reference of 11.598513 MHz that the
framework cannot give yet.

### Example 5: where the cascade goes, the Sega Saturn

The machine changes between four rates. Each is a core clock and twice that for the memory. The last is written as 16 and 32 times the colour clock.

<!-- fit 56.875,113.75 53.375,106.75 53.7481999,107.4963998 315/88*16,315/88*32 -->
```text
$ python3 img/clock_math.py fit 56.875,113.75 53.375,106.75 53.7481999,107.4963998 315/88*16,315/88*32
set 1: 56.875, 113.75 MHz; common multiple 113.75 MHz = 50 MHz x 91/40
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       1       113.75        exact  273 / 5 / 24             -             -
set 2: 53.375, 106.75 MHz; common multiple 106.75 MHz = 50 MHz x 427/200
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       1       106.75         -180  111 / 2 / 26          +195         exact
set 3: 53.7481999, 107.4964 MHz; common multiple 107.4964 MHz = 50 MHz x 537481999/250000000
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       1     107.4964       +33.49  301 / 5 / 28          -234        +0.022
set 4: 57.2727273, 114.545455 MHz; common multiple 114.545455 MHz = 50 MHz x 126/55
  pulses   clock, MHz      one PLL  M / N / C       other side  two in a row
       1   114.545455        exact  252 / 5 / 22             -             -
plan with 4 PLLs, largest error 180 ppm:
  M 273 / N 5 (VCO 2730 MHz): set 1 at 113.75 MHz (C 24), exact
  M 111 / N 2 (VCO 2775 MHz): set 2 at 106.730769 MHz (C 26), -180 ppm
  M 301 / N 5 (VCO 3010 MHz): set 3 at 107.5 MHz (C 28), +33.49 ppm
  M 252 / N 5 (VCO 2520 MHz): set 4 at 114.545455 MHz (C 22), exact
the cascade pays most for set 2: two PLLs in a row reach it exactly (one PLL more, or a clock of the core as the reference: --ref)
```
<!-- end -->

Two rates are exact. Of the other two, PAL 320 is 180 ppm off and NTSC 320 is 33.5 ppm off, so the cascade goes to PAL 320 (step 6). That is what the port has, and NTSC 320 keeps its
33.5 ppm. We tried the other way round: the cascade for NTSC 320, and PAL 320 from the graphics memory's 166.667 MHz clock. It was closer on paper and met timing, but on a board only one of five
PAL starts was seen to reach its game, for a reason that we have not found. So the released clocks stay. A fit on paper is not a working core.

## 6. What this does not do

- It knows the limits of the data sheets and nothing else: not which PLL places can be chained, not the routes, not the timing, not jitter or lock.
- It plans against the number that it is given. The DE10-Nano's own setting is sometimes a rounded number, and the original machine's clock may be another one again
  (section 13 of the other page).
- It does not search a cascade for several sets at once, and it does not plan uneven ticks.
- The weights are a choice. Two people can weigh the same core differently and both be right.

## Sources

1. The DE25 framework's [DE25_PLL.md](https://github.com/mcfbytes/Template_MiSTer/blob/de25-framework/docs/DE25_PLL.md): the PLL places, both kinds of cascade, and `pll-search.py`.
2. MAME, [src/mame/namco/namcona1.cpp](https://github.com/mamedev/mame/blob/62b5923cebebb89e8614a959d6eea15c3ea866b5/src/mame/namco/namcona1.cpp): the clocks of the Namco NA-1 board.
