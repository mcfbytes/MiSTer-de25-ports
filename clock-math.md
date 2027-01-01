# How close can an integer PLL get?

The DE10-Nano makes a core's clock with a fractional PLL. The DE25-Nano has integer PLLs only. This page works out how far apart the two can be, where the
worst cases are, and what future cores can expect. It belongs to [How exact is a clock?](README.md#how-exact-is-a-clock) in the README.

## In plain words

A PLL makes a core's clock from the board's 50 MHz, a little like a pair of gear wheels makes one speed from another. The DE10-Nano can set its ratio almost
without steps. The DE25-Nano can only choose wheels with whole numbers of teeth, and only up to a certain size. Many ratios come out exactly, the others nearly.

- **So far:** 168 of the 210 released cores run at exactly the DE10-Nano's clock, 189 are less than 1 ppm (one part in a million) away, and 208 are within
  50 ppm. 50 ppm is what a standard quartz crystal sold today may be off when it is new. Every clock in every machine and on both boards has such an error.
- **The two exceptions:** the Sharp X68000 (+71 ppm, in the 15 and 24 kHz picture modes) and Irem M72 (+60 ppm, with the 57 Hz option). 71 ppm is a quarter of a
  second in an hour. Their other modes are closer. On paper both can be improved; that has not been built.
- **The worst that can happen:** a single PLL can miss a clock by up to 1,610 ppm, about 6 seconds in an hour. That is more than a normal crystal's error.
  It happens only close to simple fractions of 50 MHz, such as 49.92 or 50.11 MHz, and real machines with such clocks exist.
- **The way out:** a second pair of gear wheels. Two PLLs in a row miss a single clock by at most 5.3 ppm, usually by about 0.01 ppm. A core can do that once.
  A future core with one difficult clock can therefore get it nearly exact. A core with two or more may keep an error of tens of ppm, rarely of hundreds.

So "no fractional PLL" does not mean "cannot have the right frequency". It means that some clocks cost a second PLL, and that PLLs can run out. This page is about
frequency only. Whether a core is accurate depends on much more.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/clock-math-ranges-dark.svg">
  <img src="img/clock-math-ranges-light.svg" width="820" alt="Clock variation in ppm: a new standard crystal plus or minus 50, temperature 50 more, ageing 5; DE10-Nano measured -17.7, DE25-Nano -4.7; cores from -27 to +71, with 189 of 210 within 1">
</picture>

*What to see: the orange row is what the DE25-Nano's PLLs add. All cores but two lie inside the grey band. Section 8 explains each row.*

## 1. The question

$f$ is the **wanted clock**: the clock that the same core has on the DE10-Nano. $f'$ is the clock that the DE25-Nano makes. The error is

$$e = \frac{f' - f}{f} \times 1{,}000{,}000 \text{ ppm}$$

Both boards start from a nominal 50 MHz, so we use the ratio $r = f / 50\text{ MHz}$. The error of the 50 MHz itself passes through any PLL unchanged. It is the
subject of section 8, not of sections 3 to 7.

Each result is marked by where it comes from:

| Mark | Meaning |
|---|---|
| **derived** | follows from the assumptions by the steps shown |
| **enumerated** | every possible setting was tried |
| **sampled** | random wanted clocks, each with a full search |
| **read** | stands in a source, which is named |
| **assumed** | our choice; another choice changes the numbers |

## 2. Limits and assumptions

An integer PLL divides its reference by $N$, multiplies by $M$ to get its internal clock (the VCO), and divides that by $C$ for each output:

$$r = \frac{M}{N \cdot C} \qquad (M, N, C \text{ whole numbers})$$

| | DE25-Nano, Agilex 5 [1, 2] | DE10-Nano, Cyclone V [3] |
|---|---|---|
| kind | "can only function as integer PLLs" | integer or fractional: $M$ may have a fraction $K / 2^{k}$ with $k$ = 8, 24 or 32 |
| $M$ | 4 to 320 | not needed here |
| $N$ | 1 to 110; from 50 MHz only 1 to 5, because 50 MHz / $N$ must be 10 MHz or more | 1 in fractional mode, because 50 MHz / $N$ must be 50 MHz or more |
| $C$ | 1 to 510 | not needed here |
| VCO | 600 to 3,200 MHz (speed grade 4S) | 600 to 1,600 MHz |
| clock at the phase detector | 10 to 325 MHz | 5 to 325 MHz, in fractional mode 50 to 160 MHz |
| two in a row | at most two, and not at every PLL's place [4] | not looked at |

What we assume:

- **Range.** Wanted clocks from 10 to 120 MHz. The clocks in [de25-clocks.md](de25-clocks.md) run from 3.6 to 106 MHz, nine out of ten of them between 17 and 85 MHz.
- **Spread.** "Random" means every frequency in the range is equally likely. Equal steps of the logarithm would give smaller errors (section 3), so we use the
  less favourable one.
- **50 MHz is the only reference.** The clock chip on the DE25-Nano has a finely adjustable output too. The framework uses it for the HDMI picture clock only, so
  that nothing moves a core's clock [5]. It has not been tried for a core, and no number here uses it.
- **The limits of the data sheets are the only limits.** In a real chip a setting also needs a free PLL, a path to it, and good timing.

## 3. One clock, one PLL

These limits leave 521 different VCO clocks, and 50,168 different clocks between 10 and 120 MHz (enumerated). The spaces between them are very uneven.

**Proposition 1: the hole beside a simple ratio.** Let $r = p/q$ in lowest terms, and let $r' = M'/(N'C')$ be any other clock that the PLL can make. Then

$$\frac{|r' - r|}{r'} \ge \frac{1}{320 q}$$

*Derivation.* With $D' = N'C'$ we have $|r' - r| = |M'q - pD'| / (qD')$. The top is a whole number and not zero, so it is at least 1. Dividing by $r' = M'/D'$ leaves
$1/(qM')$, and $M'$ is at most 320. ∎

The smaller the bottom number $q$, the wider the hole. This is the same pattern as in lists of fractions with limited size (Farey sequences): 1/1 keeps its neighbours far away.
Beside 50 and 100 MHz ($q = 1$) nothing can be closer than 3,125 ppm. A wish in the middle of such a hole misses by at least $1/641$, or 1,560 ppm, and no better search can change that.

<!-- simple -->
| beside 50 MHz x | MHz | derived: at least | enumerated: below | enumerated: above | largest error there |
|---|---|---|---|---|---|
| 1 | 50 | 3,125 | 3,125 | 3,175 | 1,585 |
| 2 | 100 | 3,125 | 3,125 | 3,226 | 1,610 |
| 3/2 | 75 | 1,562 | 1,626 | 1,626 | 814 |
| 4/3 | 66.67 | 1,042 | 1,064 | 1,087 | 543 |
| 5/4 | 62.5 | 781 | 816 | 784 | 408 |
| 6/5 | 60 | 625 | 850 | 817 | 425 |
| 8/7 | 57.14 | 446 | 481 | 472 | 240 |
| 12/11 | 54.55 | 284 | 314 | 292 | 157 |
| 23/21 | 54.76 | 149 | 217 | 198 | 109 |
| 173/176 | 49.15 | 18 | 49 | 25 | 25 |
<!-- end -->

*Sizes in ppm. The derived value is a lower limit for the hole; the real hole is close to it for the simplest ratios.*

**Proposition 2: no error is larger than this.** For every wanted clock from 6.3 to 2,600 MHz one PLL reaches an error of at most

$$\frac{1}{2 (320 - 5r)}$$

*Derivation.* Take $N = 5$ and the largest $C$ with $5Cr \le 320$. Then $5Cr > 320 - 5r$. Let $M$ be the whole number nearest to $5Cr$. It is at most 320 and at most one half
away, so the error is at most $0.5 / (320 - 5r)$. The VCO is $10 M$ MHz and stays between 600 and 3,200 MHz as long as $320 - 5r \ge 60$, which holds up to 2,600 MHz. $C \le 510$ needs $r > 64/511$, or 6.3 MHz. ∎

Up to 120 MHz this gives 1,623 ppm. With Proposition 1 the largest error is therefore fixed between 1,560 and 1,623 ppm by derivation alone. The enumeration finds
**1,610 ppm, at 100.16 MHz**:

<!-- gaps -->
| largest error, ppm | at, MHz | between | and | derived limit there, ppm |
|---|---|---|---|---|
| 1,610 | 100.161 | 100.0000 = 50 x 2 | 100.3226 = 50 x 311/155 | 1,613 |
| 1,585 | 50.079 | 50.0000 = 50 x 1 | 50.1587 = 50 x 316/315 | 1,587 |
| 1,565 | 99.844 | 99.6875 = 50 x 319/160 | 100.0000 = 50 x 2 | 1,613 |
| 1,565 | 49.922 | 49.8438 = 50 x 319/320 | 50.0000 = 50 x 1 | 1,587 |
| 814 | 74.939 | 74.8780 = 50 x 307/205 | 75.0000 = 50 x 3/2 | 1,600 |
| 812 | 75.061 | 75.0000 = 50 x 3/2 | 75.1220 = 50 x 308/205 | 1,600 |
| 788 | 24.980 | 24.9606 = 50 x 317/635 | 25.0000 = 50 x 1/2 | 1,575 |
| 787 | 25.020 | 25.0000 = 50 x 1/2 | 25.0394 = 50 x 318/635 | 1,575 |
<!-- end -->

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/clock-math-largest-dark.svg">
  <img src="img/clock-math-largest-light.svg" width="820" alt="Largest error of one PLL for wanted clocks from 10 to 120 MHz: mostly 100 to 400 ppm, with spikes of 1,565 to 1,610 ppm beside 50 and 100 MHz, below the derived limit">
</picture>

*What to see: the blue line is the worst case in each quarter of a MHz. It touches the derived limit only beside 50 and 100 MHz. Most real clocks (dots) lie far below it, some do not.*

**The usual error is much smaller than the largest** (enumerated, in ppm):

<!-- one -->
| wanted clocks spread evenly over | median | 90 % | 99 % | 99.9 % | largest |
|---|---|---|---|---|---|
| the frequency, 10 to 120 MHz | 27.2 | 107 | 406 | 1,400 | 1,610 |
| its logarithm | 16.0 | 76.9 | 310 | 1,271 | 1,610 |
<!-- end -->

**It grows with the clock.** A higher clock needs a smaller $C$, and one step of a small $C$ is a bigger jump. The median is close to half a ppm for each MHz:

<!-- bands -->
| wanted clock, MHz | median | 99 % | largest | derived limit |
|---|---|---|---|---|
| 10 to 20 | 7.29 | 113 | 526 | 1,572 |
| 20 to 40 | 14.6 | 201 | 788 | 1,582 |
| 40 to 60 | 24.7 | 575 | 1,585 | 1,592 |
| 60 to 80 | 34.8 | 378 | 814 | 1,603 |
| 80 to 100 | 45.1 | 563 | 1,565 | 1,613 |
| 100 to 120 | 55.4 | 612 | 1,610 | 1,623 |
<!-- end -->

## 4. Several clocks

### With a fixed ratio

Many cores need clocks in exact ratios, such as the machine's clock and twice that for the SDRAM.

**Proposition 3.** One PLL makes the clocks $f_1, f_2, \dots$ with exact ratios if, and only if, one of its VCO clocks $V$ is a whole multiple $kF$ of their lowest common multiple $F$, and all counters
$C_i = k \cdot F / f_i$ are 510 or below. If $F$ is only nearly met, all of them have the error of $F$.

*Derivation.* All outputs divide one VCO: $V = C_1 f_1 = C_2 f_2 = \dots$ So $V$ is a common multiple of the clocks, that is $V = kF$ and $C_i = kF/f_i$. A common factor on
all clocks does not change the ratios. ∎

If the fastest clock is a multiple of all the others (1 : 2, 1 : 2 : 4, 1 : 3), then $F$ is that fastest clock and the set costs almost nothing extra. For 1 : 2 : 3 it is twice the fastest
clock, and the error doubles. Enumerated, for a fastest clock of 10 to 120 MHz, in ppm:

<!-- ratios -->
| clocks from one PLL | common multiple / fastest clock | median | 90 % | 99 % | largest |
|---|---|---|---|---|---|
| one clock | 1 | 27.2 | 107 | 406 | 1,610 |
| 1 : 2 | 1 | 27.2 | 107 | 406 | 1,610 |
| 1 : 2 : 4 | 1 | 29.9 | 108 | 419 | 1,610 |
| 1 : 3 | 1 | 28.0 | 107 | 410 | 1,610 |
| 1 : 2 : 3 | 2 | 55.8 | 208 | 692 | 1,664 |
| 3 : 4 | 3 | 81.6 | 313 | 1,033 | 1,669 |
| 1 : 4 : 5 | 4 | 130 | 423 | 1,212 | 4,016 |
<!-- end -->

Proposition 2 holds for $F$ too, as long as no counter needs more than 510. In the last row that happens, and the largest error grows.

### Without a fixed ratio

Two unrelated clocks from one VCO are a different matter: one setting has to suit both. Sampled, the larger error of the two, in ppm:

<!-- two -->
| two unrelated clocks, 3,000 random pairs | median | 90 % | 99 % |
|---|---|---|---|
| DE25-Nano, one integer PLL for both | 522 | 1,246 | 4,354 |
| DE25-Nano, one integer PLL for each | 51.1 | 155 | 870 |
| DE10-Nano, one fractional PLL for both | 489 | 2,722 | 10,954 |
<!-- end -->

The last row is worth a look. A fractional PLL can hit *one* clock, but its outputs also divide by whole numbers. For two unrelated clocks from one PLL (VCO 600 to 1,600 MHz)
the DE10-Nano is no better off. With a PLL for each clock it has no such errors.

So unrelated clocks need a PLL each. The Agilex 5 of this board has 11 IOPLLs, and eight of them can be used beside the processor's memory [5]. The framework takes three for itself and the
graphics memory one more, which leaves four to five for a core. The DE10-Nano can also rewrite a core's PLL while it runs. Here a core's PLLs are fixed, so a core with four picture rates
needs four settings that exist at the same time. That, and not the arithmetic, is where the X68000 and the Saturn meet the limit.

## 5. Two PLLs in a row

The output of one PLL can be the reference of a second one (a cascade):

$$r = \frac{M_1 M_2}{N_1 C_1 N_2 C_2}$$

$N_2$ brings nothing new. The second phase detector needs 10 MHz or more, so $C_1 N_2$ is at most 3,200/10 = 320. $C_1$ may go up to 510, so it can take over the factor $N_2$, and the search needs $N_2 = 1$ only.

**Proposition 4.** Beside $r = p/q$ no other clock of a cascade is closer than $1/(320^2 q)$, which is $9.8/q$ ppm.

*Derivation.* As in Proposition 1, with $M_1 M_2 \le 320^2 = 102{,}400$ in place of $M'$. ∎

So a cascade is not perfect either: a wish such as 50.00025 MHz must miss by about 4.9 ppm or more. We have **no derivation of an upper limit** for all clocks. The largest error is
enumerated: all holes of the cascade between 10 and 120 MHz were searched down to 1 ppm. The usual error is sampled. In ppm:

<!-- cascade -->
| two PLLs in a row | median | 90 % | 99 % | 99.9 % | largest |
|---|---|---|---|---|---|
| one clock (or 1 : 2, 1 : 4, 1 : 3), 20,000 samples | 0.010 | 0.041 | 0.095 | 0.176 | 5.24 (enumerated) |
| 1 : 2 : 3, 4,000 samples | 0.019 | 0.075 | 0.170 | - | - |
<!-- end -->

<!-- cascgaps -->
| largest error, ppm | at, MHz |
|---|---|
| 5.24 | 100.00052 |
| 5.20 | 99.99948 |
| 5.07 | 50.00025 |
| 5.04 | 49.99975 |
| 3.24 | 74.99976 |
| 2.77 | 24.99993 |
<!-- end -->

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/clock-math-errors-dark.svg">
  <img src="img/clock-math-errors-light.svg" width="820" alt="Share of clocks against error: one PLL reaches half of all clocks within 27 ppm, two in a row within 0.01 ppm; 80 percent of the released cores have no difference at all">
</picture>

*What to see: read upwards from an error in ppm. At 10 ppm one PLL has met 23 % of random clocks, the cascade practically all. The black line starts at 80 %, because 168 cores have no error at all.*

**What it costs.** One more PLL, a place where both PLLs can be chained, and the first PLL's jitter in the second one's input. The framework allows one cascade per core [5]. 24 ports in this
repository have one. On one board the PlayStation core's cascaded clock was counted against the 50 MHz and agreed with its calculated value within 0.01 ppm [5].

### Would a multiple of the clock help?

A core could run a PLL at 2, 3 or more times its clock and use every second or third pulse only. That alone gains nothing.

**Proposition 4a.** For a wanted clock of 10 MHz or more, every clock that one PLL reaches by way of a multiple $kf$ it also reaches directly.

*Derivation.* If the PLL makes $kf = V/C$, then $f = V/(kC)$. The counter $kC = V/f$ is at most 3,200/10 = 320, so it is a counter that the PLL has. ∎

The reverse is not true: many clocks that can be made directly have no exact double or triple (enumerated: 25,079 of the 50,168 clocks between 10 and 120 MHz have no exact double).
A multiple is useful for something else, in the next part.

**But a core can often choose another multiple of what the machine really uses.** The Namco NA-1 is the bad example of the close-ups in section 7: its 50.113 MHz crystal lies in the hole beside 50 MHz, and one PLL misses it by 913 ppm.
Two, three or four times 50.113 MHz are no better. According to MAME [11], though, the processors and the sound of that board run from a quarter of it, 12.52825 MHz. A core that counts in steps of this clock has more choice (enumerated):

| core clock | as a multiple of the 12.52825 MHz | one PLL misses by |
|---|---|---|
| 50.113 MHz, the crystal itself | 4 | +913 ppm |
| 25.0565 MHz | 2 | -12.8 ppm |
| 37.58475 MHz | 3 | +38.8 ppm |
| 62.64125 MHz | 5 | +38.8 ppm |
| 75.1695 MHz | 6 | +38.8 ppm |

Every sixth pulse of 75.1695 MHz gives the processor's clock, and the five between are free for the memory. So the hole beside a simple ratio can be avoided when the crystal's own frequency is not needed anywhere. MAME does not say how the board makes
its picture clock; if that needs the full 50.113 MHz, this way is closed and the cascade is the better one (0.002 ppm). This is arithmetic, not a port.

### Leaving out pulses (an idea, not built)

A PLL can be set a little too fast, and a clock gate then leaves out a pulse now and then. With an error of $e$ (as a plain fraction, not in ppm) one pulse in $(1 + e)/e$ has to go, and the **average** is then
as exact as wanted. This is derived, with the settings of section 3:

| case | too fast by | one pulse left out in | length of each pause |
|---|---|---|---|
| Saturn, NTSC 320 | 33.5 ppm | about 29,900, or 30 in a frame | 18.6 ns |
| Sharp X68000, 15 and 24 kHz | 71.2 ppm | about 14,000 | 25.7 ns |
| the widest hole, above 100 MHz | 3,226 ppm | 311 | 10 ns |

- **For it:** it needs no second PLL, so it also works for the second and third difficult clock, where a cascade is no longer free. A pause makes a period longer and never shorter, so logic that meets its timing still does.
  If the whole core pauses together, the ratios inside it stay exact.
- **With a multiple:** if the gate works on 2 or 3 times the clock and a divider follows it, one pause is only a half or a third as long. The fast clock has to meet timing, though.
- **Against it:** the rate is right on average only. A real machine's clock is steady and a little off; this one would be exact and uneven. Which of the two is nearer to the original is a matter of view. On a CRT the pauses
  would have to fall into the blanking. Memory controllers and everything that talks to another clock have to cope with them.

Some cores already do this for a part of the machine: the Saturn port makes its sound and CD rates with enables that leave out pulses, so these do not have the 33.5 ppm. For a whole core it has not been built or tried here,
and no number in the other sections uses it. For the offsets of today's cores we see no need for it.

## 6. The DE10-Nano's side

A fractional PLL has steps too.

**Proposition 5.** With a fraction of $k$ bits and 50 MHz at the phase detector the VCO moves in steps of $50\text{ MHz}/2^k$. The error of an output is at most half a step of the VCO, divided by the VCO.

For 32 bits the step is 0.012 Hz and the error at most 0.00001 ppm; for 24 bits it is 3.0 Hz and 0.0025 ppm (derived, with the lowest VCO clock of 600 MHz). For one clock the DE10-Nano is
therefore exact for every practical purpose, and the difference between the boards is the DE25-Nano's error alone.

In practice the DE10-Nano's *setting* is often rounded by hand. In 8 rows of [de25-clocks.md](de25-clocks.md) the difference is +0.127 ppm: the DE10-Nano has the NTSC clock with its decimals cut off (42.95454 MHz),
and the DE25-Nano has the exact fraction (945/22 MHz). There the integer PLL is the one nearer to the nominal value, by a margin that nobody will notice.

## 7. The model and the 210 released cores

**The clocks of real machines are not random.** If they were, one PLL would meet 2.5 % of them within 1 ppm. The list has 75 different clocks. One PLL
makes 38 of these to the last printed digit, because they are simple fractions of 50 MHz: 48 MHz is 24/25, and the NTSC family is made of 315/88 MHz, for example 42.954545 MHz = 50 x 189/220.
With these, near misses, and cascades, 189 of the 210 cores come out within 1 ppm.

For each of the 21 cores with 1 ppm or more, this is the best that one PLL can do for the clocks that must keep their ratio, and what a cascade could do for the same clocks:

<!-- cores -->
| core and mode | DE10-Nano, MHz | port, ppm | best single PLL, ppm | its ratio to 50 MHz | cascade, ppm | why the port is where it is |
|---|---|---|---|---|---|---|
| Sharp X68000 | 38.8636 | +71.2 | +0.2 | 171/220 | -0.021 | four picture clocks, no PLL left: two share one |
| Irem M72 | 33.1502 | +60.1 | +60.1 | 61/92 | +0.005 | one PLL for this mode; a cascade was not tried |
| Sega Saturn | 53.7482 | +33.5 | +33.5 | 43/40 | +0.022 | the cascade is spent on another mode |
| Sega Saturn, with an SDRAM module on JP2 | 53.7482 | +33.5 | +33.5 | 43/40 | +0.022 | the cascade is spent on another mode |
| Game Boy Advance | 100.663 | +33.5 | +33.5 | 151/75 | +0.046 | one PLL; the cascade was not used |
| NES / Famicom | 26.6017 | +32.0 | +32.0 | 83/156 | -0.076 | one PLL; the cascade was not used |
| PlayStation | 53.2034 | +32.0 | +32.0 | 83/78 | +0.002 | the cascade is spent on the CPU clock |
| Nintendo 64 | 49.6565 | -27.3 | -27.3 | 144/145 | -0.040 | the cascade is spent on NTSC |
| Macintosh LC | 25.175 | +17.4 | +17.4 | 287/570 | 0.000 | one PLL; the cascade was not used |
| Acorn Archimedes | 50.35 | +17.4 | +17.4 | 287/285 | 0.000 | one PLL; the cascade was not used |
| ColecoVision, SG-1000 | 42.666 | +15.6 | +15.6 | 64/75 | +0.010 | one PLL; the cascade was not used |
| Coleco Adam | 42.666 | +15.6 | +15.6 | 64/75 | +0.010 | one PLL; the cascade was not used |
| Commodore 16 and Plus/4 | 28.3752 | -5.9 | -5.9 | 227/400 | -0.010 | one PLL; the cascade was not used |
| Magnavox Odyssey 2 / Videopac | 35.469 | -5.7 | -5.7 | 227/320 | -0.002 | the cascade is spent on another mode |
| Atari 7800 | 14.1876 | -5.6 | -5.6 | 227/800 | +0.002 | one PLL; the cascade was not used |
| Commodore 128 | 31.528 | -5.6 | -5.6 | 227/360 | +0.019 | one PLL; the cascade was not used |
| Commodore 64 | 31.528 | -5.6 | -5.6 | 227/360 | +0.019 | one PLL; the cascade was not used |
| Commodore VIC-20 | 35.4689 | -5.5 | -5.5 | 227/320 | +0.003 | one PLL; the cascade was not used |
| TRS-80 Model I | 42.578 | +2.9 | +2.9 | 109/128 | -0.010 | one PLL; the cascade was not used |
| 3DO | 49.0908 | +2.2 | +2.2 | 54/55 | -0.008 | one PLL; the cascade was not used |
| Sharp MZ | 70.9376 | -1.4 | -1.4 | 227/160 | 0.000 | one PLL; the cascade was not used |
<!-- end -->

With one exception every port has the best setting that a single PLL allows. The last but one column is arithmetic only: a cascade has to fit, and it can be used once.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/clock-math-closeups-dark.svg">
  <img src="img/clock-math-closeups-light.svg" width="820" alt="Reachable clocks beside 50 MHz, beside the Irem M72's 99.4505 MHz with neighbours at -61 and +60 ppm, and beside the X68000's 38.8636 MHz with one at 0.2 ppm">
</picture>

*What to see: above, the empty space around 50 MHz. In the middle, a wish that falls between two reachable clocks. Below, a wish that can be met, by a PLL that the port does not have.*

**Irem M72, +60 ppm, 57 Hz option only.** The DE10-Nano uses 50 x 181/91 = 99.4505 MHz and a third of it. An exact copy needs
$M/(NC) = 181/91$. $M$ up to 320 leaves only $M = 181$ and $NC = 91 = 7 \times 13$. $N$ is at most 5 and must divide 91, so $N = 1$. Then the VCO would run at 50 x 181 = 9,050 MHz, far above 3,200 MHz. So one PLL cannot do it (derived).
(The third, 33.1502 MHz, could be exact alone: 50 x 181/273. But then the clock of three times that cannot come from the same PLL.)
Its neighbours are 179/90 (-61 ppm) and 183/92 (+60 ppm); the port has the better one. The wish lies almost in the middle of the hole, which is bad luck, not a rule.
A cascade from the core's own PLL makes the clock **exactly** on paper: 50 x 48 = 2,400 MHz, / 156, x 181, / 28. This has not been built.

**Sharp X68000, +71 ppm, 15 and 24 kHz modes only.** Here one PLL could do it: 50 x 171/220 is 0.2 ppm away. But the machine has four unrelated picture clocks, and the port uses all eight PLLs. Each of the four
alone could be within 18.1 ppm (-10.2, +0.2, +17.4 and +18.1). Two of them have to share one PLL, and the pair ended at +71 and -7. Its [notes](cores/X68000/files/de25/NOTES.md) name a
closer pair, +40 and -38, which needs a change of the framework. The CPU's clock is exact; only the picture's rate is affected.

## 8. Beside the variation of the hardware

The picture at the top puts four kinds of numbers on one scale. They are not of equal weight.

- **Allowed by a maker (read).** A common crystal of today is allowed ±50 ppm at 25 °C, ±50 ppm more over 0 to 70 °C, and ±5 ppm in the first year [6]. A limit is not a spread: a data sheet does not say how many
  parts are near it.
- **Added together.** All three at their limit give ±105 ppm. We add them in full, because a limit is a promise about the worst part. A root of the sum of squares would give ±71 ppm, but it needs independent
  errors with a known spread, and the data sheet gives none.
- **From the time itself (read).** Texas Instruments' manual of 1982 for the TMS9918A video chip family asks for a crystal of 10.738635 MHz ±0.005 %, which is ±50 ppm, and allows an external clock from 10.738098
  to 10.739172 MHz, again ±50 ppm [7]. The chip is in the TI-99/4A, the first MSX machines, the SG-1000 and others [8]. It is the only such figure we found and read for machines in our list.
  It is what the chip's maker asked for, not a measurement of the machines.
- **Reported by others.** The NES (±2 ppm, no method given), the PAL PSone (-357 ppm) and the Super Nintendo's sound (up to +5,700 ppm) are explained in the [README](README.md#where-the-variation-comes-from).
- **Measured by us.** One board of each kind on one day: -17.7 ppm and -4.7 ppm ([README](README.md#two-boards-measured)).
- **Not on the scale.** The capacitors beside a crystal pull it too, by 45 ppm per picofarad in one maker's example ([README](README.md#where-the-variation-comes-from)). That is a slope, not a range, so it has no bar.

Where the 210 cores lie:

<!-- tolerance -->
| within | released cores | outside |
|---|---|---|
| ±1 ppm | 189 of 210 (90.0 %) | 21 cores, all in the table of section 7 |
| ±10 ppm | 198 of 210 (94.3 %) | Sharp X68000 (+71), Irem M72 (+60), Saturn (+33), Saturn with an SDRAM module (+33), Game Boy Advance (+33), NES / Famicom (+32), PlayStation (+32), Nintendo 64 (-27), Macintosh LC (+17), Acorn Archimedes (+17), ColecoVision, SG-1000 (+16), Coleco Adam (+16) |
| ±30 ppm | 203 of 210 (96.7 %) | Sharp X68000 (+71), Irem M72 (+60), Saturn (+33), Saturn with an SDRAM module (+33), Game Boy Advance (+33), NES / Famicom (+32), PlayStation (+32) |
| ±50 ppm | 208 of 210 (99.0 %) | Sharp X68000 (+71), Irem M72 (+60) |
| ±100 ppm | 210 of 210 (100.0 %) | none |
<!-- end -->

**What this supports.** 208 of 210 cores differ from the DE10-Nano by less than a new standard crystal may differ from its label. All 210 are below 100 ppm, the sum of the limits for a new crystal and for temperature. If the errors of
two machines were spread evenly over ±50 ppm (assumed), the two would differ by more than 33 ppm in 45 % of cases, by more than 60 ppm in 16 %, and by more than 71 ppm in 8 %.

**What speaks against us.**

- The X68000 and M72 modes are outside ±50 ppm. "All cores are within the tolerance" is only true if temperature is counted in full. At room temperature it is not true for these two.
- TI's ±50 ppm is the limit for the whole range of operating conditions. By that measure an extra 60 ppm would not be allowed.
- Some makers wanted more. Motorola's data sheet for the MC6847 video chip gives 3.579535 MHz as the lowest clock, 10 Hz or 2.8 ppm under the nominal value [9]. (Its highest value, 3.597555 MHz, looks like a misprint of
  3.579555.) Good crystals, or an adjusted one, are much better than ±50 ppm.
- A tolerance does not excuse an offset. The crystal's error is different on every board and can go either way; the PLL's offset is the same on every board and comes on top.

## 9. Future cores

Two ways to look at it, because neither is a forecast:

- **(a) Random clocks:** sections 3 and 5.
- **(b) Clocks of real machines:** MAME's list of crystals that its developers found on real boards [10], 475 of them from 1 MHz up (resonators left out). A core usually runs at a multiple, so we took each crystal x 1, 2, 3, 4, 6 and 8 and kept
  the 1,255 clocks from 20 to 120 MHz. Each counts once, however common its machine was. The list includes terminals and office computers that nobody may ever port.

<!-- future -->
| share of clocks within | 1 ppm | 10 ppm | 30 ppm | 50 ppm | 100 ppm | largest |
|---|---|---|---|---|---|---|
| (a) random clock, 10 to 120 MHz, one PLL | 2.5 % | 23.2 % | 53.2 % | 69.9 % | 88.8 % | 1,610 ppm |
| (b) 1255 clocks from real crystals, one PLL | 18.6 % | 32.4 % | 59.6 % | 77.2 % | 91.2 % | 1,527 ppm |
| (a) with a cascade | 100.0 % | 100.0 % | 100.0 % | 100.0 % | 100.0 % | 5.2 ppm |
| (b) with a cascade | 99.8 % | 100.0 % | 100.0 % | 100.0 % | 100.0 % | 4.00 ppm |
| for comparison: the 210 released cores | 90.0 % | 94.3 % | 96.7 % | 99.0 % | 100.0 % | 71 ppm |
<!-- end -->

In list (b) 201 clocks (16 %) are met by one PLL within 0.1 ppm, because they are simple fractions of 50 MHz. The other 1,054 behave like random ones: their median error is 28.8 ppm, and the model gives 23 to 31 ppm for that range,
depending on the spread. That is a check of the model with clocks that we did not choose. 110 of the 1,255 (9 %) miss by more than 100 ppm with one PLL.

**One difficult clock** can use the cascade, and then the frequency is not a problem. **With more unrelated clocks** only one of them can. If their errors are independent (assumed) and spread as in list (b), the chance that all of them
are close is, with the one cascade given to the worst of them, and in brackets without a cascade:

<!-- several -->
| unrelated clocks in the core | all within 10 ppm | all within 30 ppm | all within 50 ppm | all within 100 ppm |
|---|---|---|---|---|
| 1 | 100 % (32 %) | 100 % (60 %) | 100 % (77 %) | 100 % (91 %) |
| 2 | 54 % (11 %) | 84 % (36 %) | 95 % (60 %) | 99 % (83 %) |
| 3 | 25 % (3 %) | 64 % (21 %) | 87 % (46 %) | 98 % (76 %) |
| 4 | 10 % (1 %) | 47 % (13 %) | 77 % (36 %) | 96 % (69 %) |
<!-- end -->

*Multiples of one another count as one clock. A core that runs out of PLLs does worse than this table, as the X68000 does.*

Eighteen examples, taken from MAME's list with the machine it names. They are examples, not plans. A core could run at another multiple and get another result.

<!-- examples -->
| crystal, MHz | seen in | clock used, MHz | one PLL, ppm | ratio to 50 MHz | cascade, ppm |
|---|---|---|---|---|---|
| 12.096 | early 1980s Atari boards | 48.384 (x 4) | +64.00 | 30/31 | 0 |
| 14.7456 | Namco System 12 | 44.2368 (x 3) | +11.03 | 261/295 | 0 |
| 17.7345 | 4 x the PAL colour clock | 53.203425 (x 3) | +32.01 | 83/78 | +0.002 |
| 18.432 | very common on arcade boards | 55.296 (x 3) | -34.04 | 94/85 | 0 |
| 24 | 1980s Konami and Data East boards | 48 (x 2) | 0 | 24/25 | 0 |
| 25.1748 | Sega System 16 | 50.3496 (x 2) | +25.37 | 287/285 | 0 |
| 26.686 | 1990s Taito boards | 53.372 (x 2) | +119.51 | 79/74 | -0.055 |
| 28.6364 | 8 x the NTSC colour clock | 57.272726 (x 2) | +0.02 | 63/55 | +0.022 |
| 30.4762 | Taito F3 | 60.95236 (x 2) | +0.34 | 128/105 | -0.098 |
| 32.2159 | Sega System 32 | 64.4318 (x 2) | -135.38 | 67/52 | +0.003 |
| 33.8688 | 1990s sound chips | 67.7376 (x 2) | +64.00 | 42/31 | 0 |
| 38.7692 | Namco System 21 | 77.53844 (x 2) | -28.48 | 107/69 | -0.016 |
| 45.1584 | Sega Model 2A video | 45.1584 (x 1) | -47.61 | 289/320 | 0 |
| 48.384 | Namco NB-1 | 48.384 (x 1) | +64.00 | 30/31 | 0 |
| 50.113 | Namco NA-1 | 50.113 (x 1) | +912.54 | 316/315 | +0.002 |
| 51.2 | Namco Super System 22 | 51.2 (x 1) | 0 | 128/125 | 0 |
| 66.6667 | later Midway boards | 66.6667 (x 1) | -0.50 | 4/3 | -0.500 |
| 101.491 | Namco System 10 | 101.4912 (x 1) | +86.71 | 203/100 | -0.005 |
<!-- end -->

The Namco NA-1 is the case to remember. Its 50.113 MHz (14 x the NTSC colour clock) falls into the hole beside 50 MHz. One PLL misses it by 913 ppm, 18 times a standard crystal's tolerance. With a cascade it is 0.002 ppm off. A porter
can also use another multiple.

## 10. What ppm do not say

- **The ratio of two clocks.** Clocks from one PLL keep their ratio exactly, whatever their error (section 4). Clocks from two PLLs do not: the PlayStation's PAL picture clock is 32 ppm fast and its CPU clock is not, so a frame has 32 ppm fewer CPU
  cycles than on the DE10-Nano, about 22 of 677,000. In the original machine such a ratio may be fixed by one crystal.
- **Changes of clock while a core runs.** The DE10-Nano moves its PLL to a new rate, and the clock wanders for a moment. The DE25-Nano switches between fixed clocks. Both differ from the original in their own way.
- **Phase.** A PLL's outputs can be shifted only in steps. That matters for memory timing, not for speed.
- **Jitter,** the unrest from one clock edge to the next, is a separate property. We have not measured it on either board. The data sheets [2, 3] give limits for both families, but for
  outputs on pins and under their own conditions, so we draw no conclusion from them. A cascade passes some of the first PLL's jitter on to the second.
- **Everything else.** A core with a perfect clock can still have wrong logic or slow memory.

## 11. Limits of this analysis

- The wanted clock is the DE10-Nano's *setting*. That is not always the original machine's clock. The ColecoVision core, for example, is set to 42.666 MHz where the console has 42.954545 MHz, 0.67 % slower on both boards
  ([notes](cores/ColecoVision/files/de25/NOTES.md)). Against that, its 16 ppm between the boards are small.
- The offsets of the cores are calculated from PLL settings. Only a few were checked on a board.
- The DE25-Nano limits are from the documents for its speed grade. The tool has the last word on each setting, and Altera marks the counter table as preliminary.
- The sampled numbers would move a little with another sample. With 20,000 clocks the median of one PLL came out as 27.9 ppm; the exact value is 27.2 ppm.
- "Future cores" is a statement about lists of clocks. Which cores will be ported, and how many clocks each has, is not known.
- We found a maker's own tolerance for one chip family in our list. For Sega, Nintendo, Sony, Sharp and the arcade boards we found none. The service manuals of the Commodore 64 and the Amiga 500 that we read name the crystal
  without a tolerance.

## 12. How to repeat it

Everything on this page comes from two scripts with Python's standard library only:

```sh
python3 img/clock_math.py             # works everything out and writes the tables into this page
python3 img/clock_math.py --check     # works everything out and compares it with this page and the README
python3 img/clock_math_pictures.py    # draws the four pictures again
```

The central numbers are worked out in two ways:

| Number | First way | Second way |
|---|---|---|
| nearest clock of one PLL | sorted list of all exact fractions | every VCO tried for each wanted clock, 3,000 random clocks: no difference |
| spread of the error | exact lengths in all 50,167 gaps | 20,000 random clocks: median 27.9 against 27.2 ppm |
| largest error | enumeration, 1,610 ppm | Propositions 1 and 2, between 1,560 and 1,623 ppm; both tested on every gap |
| nearest clock of a cascade | search in decimal numbers | a different search in whole numbers, six clocks, one of them in the widest hole: no difference |

## References

1. Altera, *Clocking and PLL User Guide: Agilex 5 FPGAs and SoCs*, 813671, version 25.1.1: [PLLs overview](https://docs.altera.com/r/docs/813671/25.1.1/clocking-and-pll-user-guide-agilex-5-fpgas-and-socs/plls-overview?contentId=tHpstxc_1c8TwJ1LGY4l~Q) and
   [PLL features](https://docs.altera.com/r/docs/813671/25.1.1/clocking-and-pll-user-guide-agilex-5-fpgas-and-socs/pll-features?contentId=uO19FpMIQCqu9ED6feHWUA) (counters).
2. Altera, *Agilex 5 FPGAs and SoCs Device Data Sheet*, 813918, [I/O PLL specifications](https://docs.altera.com/r/docs/813918/current/agilex-5-fpgas-and-socs-device-data-sheet/i/o-pll-specifications?contentId=QDqFrp9phPdPSBD3fc350g) (VCO, phase detector).
3. Altera, *Cyclone V Device Datasheet*, 683801, [PLL specifications](https://docs.altera.com/r/docs/683801/current/cyclone-v-device-datasheet/pll-specifications); read in the edition of December 2016, table 30 ([copy](https://static.chipdip.ru/lib/630/DOC046630360.pdf)).
4. The guide in [1], [PLL cascading](https://docs.altera.com/r/docs/813671/25.1.1/clocking-and-pll-user-guide-agilex-5-fpgas-and-socs/pll-cascading?contentId=bkLm2I5Q6TB4EWG678f9ow).
5. The DE25 framework's [DE25_PLL.md](https://github.com/mcfbytes/Template_MiSTer/blob/de25-framework/docs/DE25_PLL.md): the PLL sites, the cascade, and what was run on a board.
6. Abracon, *ABLS* crystal data sheet ([PDF](https://abracon.com/Resonators/ABLS.pdf)).
7. Texas Instruments, *TMS9918A/TMS9928A/TMS9929A Video Display Processors*, 1982, section 4.2.3 (page 4-4) and "External Clock Source" (page 5-4) ([PDF](http://www1.cs.columbia.edu/~sedwards/papers/TMS9918.pdf)).
8. Wikipedia, [TMS9918](https://en.wikipedia.org/wiki/TMS9918), list of machines.
9. Motorola, *MC6847/MC6847Y Video Display Generator*, 1984, page 5
   ([PDF](https://colorcomputerarchive.com/repo/Documents/Datasheets/MC6847%20MOS%20Video%20Display%20Generator%20%28Motorola%29.pdf)).
10. MAME, [src/emu/xtal.cpp](https://github.com/mamedev/mame/blob/e2351f5f9f022d207c822afcdf080448ddfd063c/src/emu/xtal.cpp), version of 2026-11-20; the frequencies are in [img/crystals.txt](img/crystals.txt).
11. MAME, [src/mame/namco/namcona1.cpp](https://github.com/mamedev/mame/blob/62b5923cebebb89e8614a959d6eea15c3ea866b5/src/mame/namco/namcona1.cpp): the clocks of the Namco NA-1 board.
