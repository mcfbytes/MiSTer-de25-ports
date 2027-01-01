# How close can an integer PLL get?

The DE10-Nano makes a core's clock with a fractional PLL. The DE25-Nano has integer PLLs only. This page works out how far apart the two can be, where the
worst cases are, and what future cores can expect. It belongs to [How exact is a clock?](README.md#how-exact-is-a-clock) in the README.
How to get from a machine's clocks to PLL settings is on a page of its own: [Fitting a set of clocks](clock-fitting.md).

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
- **A smaller help: a slower clock.** Running the PLL at two or three times the wanted clock gains nothing. But many machines divide their crystal before they use
  it. A core then needs only the slower clock and may run at any whole multiple of that. If a quarter of the crystal's rate is enough, with two or more pulses
  for each tick, the usual error falls from 27 to 10 ppm and the largest from 1,610 to 814 ppm. The holes do not go away; they move.
- **Not built for a whole core: uneven ticks.** A core can count its ticks from any clock and make one of them a pulse longer now and then. The rate is then exact
  on average, and each tick is up to one pulse off. Some sound and disc rates are made this way already.

So "no fractional PLL" does not mean "cannot have the right frequency". It means that some clocks cost a second PLL, and that PLLs can run out. This page is about
frequency only. Whether a core is accurate depends on much more.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/clock-math-ranges-dark.svg">
  <img src="img/clock-math-ranges-light.svg" width="820" alt="Clock variation in ppm: a new standard crystal plus or minus 50, temperature 50 more, ageing 5; DE10-Nano measured -17.7, DE25-Nano -4.7; cores from -27 to +71, with 189 of 210 within 1">
</picture>

*What to see: the orange row is what the DE25-Nano's PLLs add. All cores but two lie inside the grey band. Section 10 explains each row.*

## 1. The question

$f$ is the **wanted clock**: the clock that the same core has on the DE10-Nano. $f'$ is the clock that the DE25-Nano makes. The error is

$$e = \frac{f' - f}{f} \times 1{,}000{,}000 \text{ ppm}$$

Both boards start from a nominal 50 MHz, so we use the ratio $r = f / 50\text{ MHz}$. The error of the 50 MHz itself passes through any PLL unchanged. It is the
subject of section 10, not of sections 3 to 9.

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
- **50 MHz is the only reference** of a single PLL. The clock chip on the DE25-Nano has a finely adjustable output too. The framework uses it for the HDMI picture clock only, so
  that nothing moves a core's clock [5]. It has not been tried for a core, and no number here uses it.
- **The limits of the data sheets are the only limits.** In a real chip a setting also needs a free PLL, a path to it, and good timing.

## 3. One clock, one PLL

These limits leave 521 different VCO clocks, and 50,168 different clocks between 10 and 120 MHz (enumerated). The spaces between them are very uneven.

**Proposition 1: the hole beside a simple ratio.** Let $r = p/q$ in lowest terms, and let $r' = M'/(N'C')$ be any other clock that the PLL can make. Then

$$\frac{|r' - r|}{r'} \ge \frac{1}{320 q}$$

and a wanted clock halfway between the two misses both by at least $1/(640q + 1)$.

*Derivation.* With $D' = N'C'$ we have $|r' - r| = |M'q - pD'| / (qD')$. The top is a whole number and not zero, so it is at least 1. Dividing by $r' = M'/D'$ leaves
$1/(qM')$, and $M'$ is at most 320. Call the left side $x$. The clock halfway is off by $x/(2 - x)$ of itself if $r'$ is the higher one and by $x/(2 + x)$ if it is the lower one.
Both grow with $x$, and the smaller one is $1/(640q + 1)$ at $x = 1/(320q)$. ∎

The smaller the bottom number $q$, the wider the hole. Lists of fractions with limited size (Farey sequences) have the same pattern: 1/1 keeps its neighbours far away.
Beside 50 and 100 MHz ($q = 1$) nothing can be closer than 3,125 ppm. A wish in the middle of such a hole misses by at least $1/641$, or 1,560 ppm, and no better search can change that.

<!-- simple -->
| beside 50 MHz x | MHz | derived: at least | enumerated: just below it | enumerated: just above it |
|---|---|---|---|---|
| 1 | 50 | 1,560 | 1,565 | 1,585 |
| 2 | 100 | 1,560 | 1,565 | 1,610 |
| 3/2 | 75 | 781 | 814 | 812 |
| 4/3 | 66.67 | 521 | 532 | 543 |
| 5/4 | 62.5 | 390 | 408 | 392 |
| 6/5 | 60 | 312 | 425 | 408 |
| 8/7 | 57.14 | 223 | 240 | 236 |
| 12/11 | 54.55 | 142 | 157 | 146 |
| 23/21 | 54.76 | 74 | 109 | 99 |
| 173/176 | 49.15 | 9 | 25 | 12 |
<!-- end -->

*The largest error of a wanted clock in the hole on each side, in ppm. The derived value is a lower limit; for the simplest ratios the enumeration is close to it.*

**Proposition 2: no error is larger than this.** For every wanted clock from 6.3 to 2,600 MHz (the upper end is for the common multiples of section 4, not for a real output) one PLL reaches an error of at most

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

**Proposition 3: which clocks are exact.** Write a wanted clock of 6.3 MHz or more as 50 MHz x $p/q$ in lowest terms, and let $n$ be the largest of 1, 2, 3, 4 and 5 that divides $q$.
One PLL makes the clock exactly if, and only if, $p \le 64n$.

*Derivation.* $M/(NC) = p/q$ means that the VCO runs at $M/N = pC/q$ times 50 MHz. In lowest terms the bottom of $pC/q$ is $q/\gcd(q, C)$. It has to be a possible $N$, so it is a
number $n' \le 5$ that divides $q$, and $C = tq/n'$ with a whole $t$. The VCO's limits then say $12n' \le pt \le 64n'$. Such a $t$ exists if, and only if, $p \le 64n'$: if $p$ is $12n'$ or more,
$t = 1$ will do; if it is less, its multiples are less than $12n'$ apart, and the window is $52n'$ wide. The largest $n'$ allows the most. $M = pt$ is then at most 320 by itself,
and $C$ is the VCO's clock divided by the wanted one, at most 3,200/6.3, which is below 510. ∎

So every ratio with a top number up to 64 is exact, one with a top number up to 320 needs a bottom number that 5 divides, and one above 320 is never exact. 48 MHz is 24/25: exact.
The NTSC clock 42.954545 MHz is 189/220: 5 divides 220, and 189 is below 320: exact. The Irem M72's 181/91 of section 9 is not: 91 = 7 x 13, so $n = 1$, and 181 is above 64.
The rule agrees with the list of all clocks for every one of the 222,374 fractions from 10 to 120 MHz with a top number below 400 (enumerated).

## 4. Several clocks

### With a fixed ratio

Many cores need clocks in exact ratios, such as the machine's clock and twice that for the SDRAM.

**Proposition 4.** Let $F$ be the lowest common multiple of the clocks $f_1, f_2, \dots$: the slowest clock of which each of them is a whole division. One PLL makes them all exactly if,
and only if, one of its VCO clocks $V$ is a whole multiple $kF$ and all counters $C_i = k \cdot F / f_i$ are 510 or below. If the VCO only nearly meets $kF$, all of them have its error, and their
ratios are still exact.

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

Proposition 2 holds for $F$ too, as long as the counter it asks for, times the largest ratio in the set, is 510 or below. In the last row it is not, and the largest error grows.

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

**Proposition 5: a cascade has holes too.** Beside $r = p/q$ no other clock of a cascade is closer than $1/(320^2 q)$, which is $9.8/q$ ppm, and a wanted clock halfway misses
by at least $1/(2 \cdot 320^2 q + 1)$, which is 4.88 ppm for $q = 1$.

*Derivation.* As in Proposition 1, with $M_1 M_2 \le 320^2 = 102{,}400$ in place of $M'$. ∎

**Proposition 6: an upper limit.** For every wanted clock from 10 to 120 MHz two PLLs in a row reach an error below

$$\frac{2}{(319 - 5r)(316 - 5r)}$$

which is 20.0 ppm at 10 MHz and 21.4 ppm at 120 MHz.

*Derivation.* Take $N_1 = 5$, the largest $C_2$ with $w = 5 C_2 r \le 319$, and $M_2 = \lfloor w \rfloor - 1$. Then $s = w - M_2$ is at least 1 and below 2. Let the first PLL multiply by
$1 + 1/b$, that is $C_1 = b$ and $M_1 = b + 1$, with $b$ the whole number nearest to $M_2/s$. The cascade then makes $r' = (1 + 1/b) M_2 / (5 C_2)$, and its error is $(M_2/b - s)/w$.
$b$ is at most one half away from $M_2/s$. So $|M_2/b - s|$ is at most $s/(2b)$, and $b$ is at least $M_2/s - 1/2$; together $|M_2/b - s| \le s^2/(2M_2 - s)$. With $M_2 = w - s$ and $s < 2$ the
error is below $2/(w(w - 3))$, and $w$ is above $319 - 5r$. The limits hold: $b$ is between 153 and 318, so the first VCO runs at $10(b + 1)$ MHz, 3,190 MHz at most, its output is just
above 10 MHz, and the second VCO runs within 21.4 ppm of $10w$ MHz, below 3,200 MHz. ∎

So the largest error of a cascade lies between 4.88 and 21.4 ppm by derivation. The enumeration finds **5.24 ppm**. At that place, beside 100 MHz, the setting of the derivation is the best
there is: $M_1/C_1 = 309/308$, $M_2 = 309$ and $C_2 = 31$ give the same 5.24 ppm. Elsewhere the derived limit is loose, because it uses first PLLs of one kind only.
That kind proves the limit and is not one to build: its output is at the phase detector's lower end.

The enumeration is complete above 1 ppm: a stretch between two clocks of the cascade is a hole if, and only if, the clock nearest to its middle is one of its two ends, and every
stretch between 10 and 120 MHz with an error of more than 1 ppm was tested in this way. The usual error is sampled. In ppm:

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

**What it costs.** A place where two PLLs can be chained, and the first PLL's jitter in the second one's input. The framework allows one cascade per core, of one of two kinds [5]:
an extra PLL in front of the core's, or the core's own PLL in front of the PLL of a picture clock. The numbers of this section are for the first kind, where the first PLL is free.
In the second kind the core's clocks fix the first PLL, and the second one is an ordinary single PLL with another reference ([the guide](clock-fitting.md) has an example).
24 ports in this repository have a cascade. On one board the PlayStation core's cascaded clock was counted against the 50 MHz and agreed with its calculated value within 0.01 ppm [5].

## 6. A multiple of the clock

A core does not have to run at the wanted clock. It can run at a whole multiple and use every $j$-th pulse as a tick; the pulses between are free, for memory for example.

**Proposition 7: a multiple is never closer than the clock itself.** For a clock $b$ of 6.3 MHz or more and every whole $j$, the best that one PLL can do for $j \times b$ is no closer than
the best that it can do for $b$. The two are equal if, and only if, $j$ divides the counter $C$ of a best setting for $b$.

*Derivation.* If the PLL makes $V/C$ for $j \times b$, every $j$-th pulse comes at $V/(jC)$. $jC$ is a whole number. It is at most 510, because $V$ is at most 3,200 MHz and $V/(jC)$ is
next to $b$. So the PLL also makes $V/(jC)$ directly, with the same error. The other way round, a setting $V/C$ for $b$ gives the multiple $V/(C/j)$ only if $j$ divides $C$. ∎

Below 6.3 MHz the core's own counter takes the PLL's counter beyond 510, and a multiple can be closer than anything the PLL makes directly.

**So two, three or four times the wanted clock gain nothing. A slower clock can.** Suppose everything in the machine is a whole division of $1/d$ of the wanted clock $f$, because the crystal
is divided by $d$ before anything uses it. Then the core needs ticks of $b = f/d$ only, and its clock may be $j \times b$ for any whole $j$. By Proposition 7 the error to look at is that
of $b$, and $b$ is $d$ times lower than $f$. Section 3 says what that brings: the usual error grows with the clock, and the holes lie beside simple fractions of 50 MHz, now counted from $b$.
Two things limit it: the clock that a core can run at (here 10 to 120 MHz, as everywhere on this page), and the pulses that a tick needs.
For wanted clocks from 10 to 120 MHz, enumerated, in ppm:

<!-- multiple -->
| all clocks of the machine are whole divisions of | pulses for a tick | median | 90 % | 99 % | largest |
|---|---|---|---|---|---|
| the wanted clock | 1 or more | 27.2 | 107 | 406 | 1,610 |
| 1/2 of it | 1 or more | 13.8 | 53.9 | 234 | 1,585 |
| 1/2 of it | 2 or more | 23.1 | 98.4 | 341 | 1,610 |
| 1/4 of it | 1 or more | 7.43 | 27.0 | 118 | 788 |
| 1/4 of it | 2 or more | 10.2 | 42.2 | 139 | 814 |
| 1/4 of it | 4 or more | 16.8 | 84.8 | 288 | 1,610 |
| 1/8 of it | 2 or more | 4.91 | 19.2 | 67.2 | 402 |
| 1/8 of it | 4 or more | 6.32 | 27.6 | 81.1 | 408 |
| 1/8 of it | 8 or more | 10.6 | 64.0 | 197 | 571 |
<!-- end -->

- **With one pulse for a tick,** and $f/d$ at 10 MHz or more, the error is that of one PLL for $f/d$ itself (Proposition 7). For a half the largest error nearly stays: half of 100.16 MHz is 50.08 MHz, in the other wide hole.
- **The core needs memory cycles.** Each pulse that a tick must have at least takes some of the gain away. With a quarter of the clock the median is 7.4, 10.2 and 16.8 ppm for one, two and four pulses.
- **With as many pulses as the divider** the core is at least as fast as the wanted clock. The median still falls, because 5/4 or 3/2 of the wanted clock are open. For a half and a quarter
  the largest error does not: near 100 MHz no other multiple fits below 120 MHz.
- **The holes that remain** are where $f/d$, or all of its multiples that fit, lie beside simple fractions. For a quarter and two pulses the worst is 814 ppm at 99.92 MHz: two, three and
  four pulses mean 49.96, 74.94 and 99.92 MHz, and each of these is in a hole.

**When this way is closed:**

- The machine uses the full rate somewhere, for example as its pixel clock. Two dividers without a common factor have the same effect: a machine that uses a half and a third of its crystal needs the crystal's rate.
- The machine has a second clock that is no whole multiple of $b$. That clock needs its own PLL (section 4).
- The core is written for one clock. Another multiple changes its counters and its memory timing. That is work on the core, not a setting.

**An example: the Namco NA-1.** Its 50.113 MHz crystal lies in the hole beside 50 MHz, and one PLL misses it by 913 ppm. According to MAME [11] the processors and the sound of that
board run from a quarter of it, 12.52825 MHz. One PLL, enumerated:

<!-- na1 -->
| pulses for a tick of 12.52825 MHz | clock, MHz | one PLL misses by, ppm | its counter C |
|---|---|---|---|
| 1 | 12.52825 | -12.8 | 178 |
| 2 | 25.0565 | -12.8 | 89 |
| 3 | 37.58475 | +38.8 | 29 |
| 4 (the crystal) | 50.113 | +912.5 | 63 |
| 5 | 62.64125 | +38.8 | 29 |
| 6 | 75.1695 | +38.8 | 29 |
| 7 | 87.69775 | -62.1 | 13 |
| 8 | 100.226 | +963.6 | 31 |
| 9 | 112.75425 | -81.2 | 17 |
<!-- end -->

The best setting for 12.52825 MHz has $C = 178 = 2 \times 89$. So one and two pulses reach -12.8 ppm, and no other multiple does (Proposition 7). MAME does not say how the board makes its
picture clock. If that needs the full 50.113 MHz, this way is closed, and the cascade is the better one (0.002 ppm). This is arithmetic, not a port.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/clock-math-three-dark.svg">
  <img src="img/clock-math-three-light.svg" width="820" alt="Largest and median error against the wanted clock from 10 to 120 MHz, for one PLL, for one PLL with a free multiple of a quarter of the clock, and for two PLLs in a row, which stay below 1 ppm but for a few steps and reach 5.2 ppm at most">
</picture>

*What to see: above, the worst case in each MHz; below, the usual one. The orange line is one example, a quarter of the clock and two or more pulses; the table has the others.
In the median the second PLL is closer than either by a factor of about a thousand or more.*

## 7. Uneven ticks (not built for a whole core)

There is a way to the right rate that needs no closer PLL. The core makes its ticks with a counter that adds a number $p$ at every pulse of the PLL's clock, and gives a tick and
takes $q$ away whenever the sum reaches $q$ (a fractional enable; $p$ is at most $q$).

**Proposition 8.** The ticks come at exactly $p/q$ of the PLL's clock on average, and two ticks are $\lfloor q/p \rfloor$ or $\lceil q/p \rceil$ pulses apart.

*Derivation.* After $n$ pulses the counter has added $np$ and given $\lfloor np/q \rfloor$ ticks. That is never a whole tick away from $np/q$. ∎

With the PLL's clock $F'$ and the wanted rate $b$, choose $p/q = b/F'$. "Leaving out a pulse" is the case in which $F'$ is too fast by a small $e$ (as a plain fraction, not in ppm):
every tick has one pulse, and one tick in $1/e$ has two. Derived, with the settings of sections 3 and 9:

<!-- enable -->
| core and rate | the PLL's clock, MHz | pulses from tick to tick | and sometimes | one pulse, ns |
|---|---|---|---|---|
| Sega Saturn, NTSC 320 | 53.75 | 1 | 2, once in 29,858 ticks | 18.6 |
| Sharp X68000, 15 and 24 kHz | 38.8664 | 1 | 2, once in 14,045 ticks | 25.7 |
| a clock just above 100 MHz, the widest hole | 100.323 | 1 | 2, once in 310 ticks | 10.0 |
| Namco NA-1, 12.52825 MHz from 75 MHz | 75 | 6 | 5, once in 74 ticks | 13.3 |
<!-- end -->

- **For it.** The rate is exact on average, from any clock, and for as many rates as are wanted. So it also serves the second and third difficult clock, where no cascade is free.
  Rates that are counted down from one such tick keep their ratios exactly. The last row needs no special PLL setting at all: 75 MHz is exact.
- **Against it.** The ticks are uneven by one pulse, 10 to 26 ns in the table. Inside the machine nothing sees that, because its logic counts ticks. What leaves the machine carries it:
  a line of an analogue picture is one pulse longer now and then, and so is a sound sample or a bit on a serial line. A real machine's clock is steady and a little off; this one is
  right on average and uneven. Which of the two is nearer to the original is a matter of view.
- **What it needs.** All of the core's logic has to wait for the tick, and its memory has to be done within the shorter spacing. With one pulse for a tick, as in the first three rows,
  the whole core stands still for a pulse, and a memory controller that runs on has to cope. Pulses can only be left out, so the PLL must be at or above the rate. With one pulse
  for a tick that means the nearest clock above, and the widest hole then counts in full, not by half.
- **PLL outputs in a fixed ratio** (the core's clock and the memory's) are not touched: both clocks run on, and only the ticks change.

Some cores here do this for a part of the machine. The Saturn port makes its sound, SMPC and CD rates with such enables, so these do not have the 33.5 ppm
([notes](cores/Saturn/files/de25/NOTES.md)). Jotego's framework has a module of this kind [12]. For a whole core it has not been built or tried here, and no number in the other sections uses it.
For the offsets of today's cores we see no need for it.

## 8. The DE10-Nano's side

A fractional PLL has steps too.

**Proposition 9.** With a fraction of $k$ bits and 50 MHz at the phase detector the VCO moves in steps of $50\text{ MHz}/2^k$. The error of an output is at most half a step of the VCO, divided by the VCO.

For 32 bits the step is 0.012 Hz and the error at most 0.00001 ppm; for 24 bits it is 3.0 Hz and 0.0025 ppm (derived, with the lowest VCO clock of 600 MHz). For one clock the DE10-Nano is
therefore exact for every practical purpose, and the difference between the boards is the DE25-Nano's error alone.

In practice the DE10-Nano's *setting* is often rounded by hand. In 8 rows of [de25-clocks.md](de25-clocks.md) the difference is +0.127 ppm: the DE10-Nano has an NTSC clock with its decimals cut off (42.95454 MHz, for example),
and the DE25-Nano has the exact fraction (there 945/22 MHz). There the integer PLL is the one nearer to the nominal value, by a margin that nobody will notice.

## 9. The model and the 210 released cores

**The clocks of real machines are not random.** If they were, one PLL would meet 2.5 % of them within 1 ppm. The list has 76 different clocks. One PLL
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

**Irem M72, +60 ppm, 57 Hz option only.** The DE10-Nano uses 50 x 181/91 = 99.4505 MHz and a third of it. One PLL cannot make that exactly (Proposition 3): 91 = 7 x 13 has none of
the factors 2 to 5, and 181 is above 64.
(The third, 33.1502 MHz, could be exact alone: 50 x 181/273, and 3 divides 273. But then the clock of three times that cannot come from the same PLL.)
Its neighbours are 179/90 (-61 ppm) and 183/92 (+60 ppm); the port has the better one. The wish lies almost in the middle of the hole, which is bad luck, not a rule.
A cascade from the core's own PLL makes the clock **exactly** on paper: 50 x 48 = 2,400 MHz, / 156, x 181, / 28. This has not been built.

**Sharp X68000, +71 ppm, 15 and 24 kHz modes only.** Here one PLL could do it: 50 x 171/220 is 0.2 ppm away. But the machine has four unrelated picture clocks, and the port uses all eight PLLs. Each of the four
alone could be within 18.1 ppm (-10.2, +0.2, +17.4 and +18.1). Two of them have to share one PLL, and the pair ended at +71 and -7. Its [notes](cores/X68000/files/de25/NOTES.md) name a
closer pair, +40 and -38, which needs a change of the framework. The CPU's clock is exact; only the picture's rate is affected.

## 10. Beside the variation of the hardware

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
| ±1 ppm | 189 of 210 (90.0 %) | 21 cores, all in the table of section 9 |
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

## 11. Future cores

Two ways to look at it, because neither is a forecast:

- **(a) Random clocks:** sections 3 and 5.
- **(b) Clocks of real machines:** MAME's list of crystals that its developers found on real boards [10], 475 of them from 1 MHz up (resonators left out). A core usually runs at a multiple, so we took each crystal x 1, 2, 3, 4, 6 and 8 and kept
  the 1,255 clocks from 20 to 120 MHz. Each counts once, however common its machine was. The list includes terminals and office computers that nobody may ever port.
- **(c) The same crystals with a free multiple:** each of the 474 crystals up to 120 MHz once, at the whole multiple between 20 and 120 MHz that one PLL meets best. This is the choice that a core has
  if it needs the crystal's full rate and is free in its multiple.

<!-- future -->
| share of clocks within | 1 ppm | 10 ppm | 30 ppm | 50 ppm | 100 ppm | largest |
|---|---|---|---|---|---|---|
| (a) random clock, 10 to 120 MHz, one PLL | 2.5 % | 23.2 % | 53.2 % | 69.9 % | 88.8 % | 1,610 ppm |
| (b) 1255 clocks from real crystals, one PLL | 18.6 % | 32.4 % | 59.6 % | 77.2 % | 91.2 % | 1,527 ppm |
| (c) the 474 crystals, each at its best multiple from 20 MHz up, one PLL | 33.8 % | 57.4 % | 85.9 % | 93.5 % | 97.7 % | 913 ppm |
| (a) with a cascade | 100.0 % | 100.0 % | 100.0 % | 100.0 % | 100.0 % | 5.2 ppm |
| (b) with a cascade | 99.8 % | 100.0 % | 100.0 % | 100.0 % | 100.0 % | 4.00 ppm |
| for comparison: the 210 released cores | 90.0 % | 94.3 % | 96.7 % | 99.0 % | 100.0 % | 71 ppm |
<!-- end -->

In list (b) 201 clocks (16 %) are met by one PLL within 0.1 ppm, because they are simple fractions of 50 MHz. The other 1,054 behave like random ones: their median error is 28.8 ppm, and the model gives 23 to 31 ppm for that range,
depending on the spread. That is a check of the model with clocks that we did not choose. 110 of the 1,255 (9 %) miss by more than 100 ppm with one PLL.

Row (c) is the friendly end, and row (b) is nearer to a core that cannot choose. What the list cannot tell is which part of its crystal a machine really needs: it has frequencies, not dividers.
For a machine that needs only $1/d$ of its crystal, the table of section 6 applies. We do not know for how many machines that is, and give no number for it.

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

Eighteen examples, taken from MAME's list with the machine it names, each at its smallest multiple from 40 MHz up. They are examples, not plans: a lower multiple can be closer
(Proposition 7), and so can a multiple of a slower clock (section 6).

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

The Namco NA-1 is the case to remember. Its 50.113 MHz (close to 14 x the NTSC colour clock) falls into the hole beside 50 MHz. One PLL misses it by 913 ppm, 18 times a standard crystal's tolerance. With a cascade it is 0.002 ppm off, and
with a quarter of the crystal as the clock to meet, one PLL is 12.8 ppm off (section 6).

## 12. What ppm do not say

- **The ratio of two clocks.** Clocks from one PLL keep their ratio exactly, whatever their error (section 4). Clocks from two PLLs do not: the PlayStation's PAL picture clock is 32 ppm fast and its CPU clock is not, so a frame has 32 ppm fewer CPU
  cycles than on the DE10-Nano, about 22 of 677,000. In the original machine such a ratio may be fixed by one crystal.
- **Changes of clock while a core runs.** The DE10-Nano moves its PLL to a new rate, and the clock wanders for a moment. The DE25-Nano switches between fixed clocks. Both differ from the original in their own way.
- **Phase.** A PLL's outputs can be shifted only in steps. That matters for memory timing, not for speed.
- **Jitter,** the unrest from one clock edge to the next, is a separate property. We have not measured it on either board. The data sheets [2, 3] give limits for both families, but for
  outputs on pins and under their own conditions, so we draw no conclusion from them. A cascade passes some of the first PLL's jitter on to the second.
- **Everything else.** A core with a perfect clock can still have wrong logic or slow memory.

## 13. Limits of this analysis

- The wanted clock is the DE10-Nano's *setting*. That is not always the original machine's clock. The ColecoVision core, for example, is set to 42.666 MHz where the console has 42.954545 MHz, 0.67 % slower on both boards
  ([notes](cores/ColecoVision/files/de25/NOTES.md)). Against that, its 16 ppm between the boards are small.
- The offsets of the cores are calculated from PLL settings. Only a few were checked on a board.
- The DE25-Nano limits are from the documents for its speed grade. The tool has the last word on each setting, and Altera marks the counter table as preliminary.
- Every whole counter from 1 to 510 counts, odd or even. Duty cycle and phase are not looked at.
- The cascade's holes are enumerated down to an error of 1 ppm. Below that we have samples only.
- Section 6 lets a core run anywhere from 10 to 120 MHz. A real core's range is narrower, and its gain from a multiple smaller.
- The sampled numbers would move a little with another sample. With 20,000 clocks the median of one PLL came out as 27.9 ppm; the exact value is 27.2 ppm.
- "Future cores" is a statement about lists of clocks. Which cores will be ported, and how many clocks each has, is not known.
- We found a maker's own tolerance for one chip family in our list. For Sega, Nintendo, Sony, Sharp and the arcade boards we found none. The service manuals of the Commodore 64 and the Amiga 500 that we read name the crystal
  without a tolerance.

## 14. How to repeat it

Everything on this page comes from two scripts with Python's standard library only:

```sh
python3 img/clock_math.py             # works everything out and writes the tables into this page and the guide
python3 img/clock_math.py --check     # works everything out and compares it with both pages and the README
python3 img/clock_math_pictures.py    # draws the five pictures again
python3 img/clock_math.py fit         # says how to ask for a plan for a set of clocks
```

The central numbers are worked out in two ways:

| Number | First way | Second way |
|---|---|---|
| nearest clock of one PLL | sorted list of all exact fractions | every VCO tried for each wanted clock, 3,000 random clocks: no difference |
| spread of the error | exact lengths in all 50,167 gaps | 20,000 random clocks: median 27.9 against 27.2 ppm |
| largest error | enumeration, 1,610 ppm | Propositions 1 and 2, between 1,560 and 1,623 ppm; both tested on every gap |
| nearest clock of a cascade | search in decimal numbers | a different search in whole numbers, six clocks, one of them in the widest hole: no difference |
| which clocks are exact | Proposition 3 | the list of all clocks, 222,374 fractions: no difference |
| largest error of a cascade | enumeration, 5.24 ppm | Propositions 5 and 6, between 4.88 and 21.4 ppm; the setting of Proposition 6 built for 3,000 random clocks: inside its limit, and never closer than the search |
| a multiple of a slower clock | the list of all clocks, each divided by every number of pulses | every VCO tried for each multiple, 300 random clocks: no difference |
| uneven ticks | Proposition 8 | the counter run pulse by pulse for the last two rows of the table |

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
12. Jotego, [jtframe_frac_cen.v](https://github.com/jotego/jtcores/blob/8eb37139863520b478a80d3e1f486da5433585c6/modules/jtframe/hdl/clocking/jtframe_frac_cen.v): a clock enable with a numerator and a denominator.
