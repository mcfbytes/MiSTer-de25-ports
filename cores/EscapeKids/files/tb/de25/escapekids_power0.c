/* SPDX-License-Identifier: GPL-3.0-or-later */

/* A VPI module for Icarus.
   $power0(scope): registers and memories without an initial value start at 0, as they do in the FPGA
   $blocks(scope): how many M20K the arrays need, each in its best shape. Arrays of 32 words or less, or of 640 bits
   or less, are left out. Arrays that synthesis removes are counted, so the figure is high
   $noise(scope): random bytes into the core's two-port RAMs
   $fill(scope): the same made-up bytes, by address, into every RAM of either board's text */
#include <stdlib.h>
#include <string.h>
#include <vpi_user.h>

static int count;

static void zero(vpiHandle h)
{
    s_vpi_value v;
    int i, x = 0;
    char *s;
    v.format = vpiBinStrVal;
    vpi_get_value(h, &v);
    s = malloc(vpi_get(vpiSize, h) + 1);
    for (i = 0; v.value.str[i]; i++) {
        s[i] = v.value.str[i] == '1' ? '1' : '0';
        x |= v.value.str[i] != '1' && v.value.str[i] != '0';
    }
    s[i] = 0;
    if (x) {
        v.value.str = s;
        vpi_put_value(h, &v, NULL, vpiNoDelay);
        count++;
    }
    free(s);
}

static void scan(vpiHandle scope)
{
    vpiHandle i, h, w;
    if ((i = vpi_iterate(vpiReg, scope)))
        while ((h = vpi_scan(i))) zero(h);
    if ((i = vpi_iterate(vpiIntegerVar, scope)))
        while ((h = vpi_scan(i))) zero(h);
    if ((i = vpi_iterate(vpiMemory, scope)))
        while ((h = vpi_scan(i))) {
            vpiHandle j = vpi_iterate(vpiMemoryWord, h);
            while (j && (w = vpi_scan(j))) zero(w);
        }
    if ((i = vpi_iterate(vpiInternalScope, scope)))
        while ((h = vpi_scan(i))) scan(h);
}

/* $power0(scope) */
static PLI_INT32 call(PLI_BYTE8 *data)
{
    vpiHandle a = vpi_iterate(vpiArgument, vpi_handle(vpiSysTfCall, NULL));
    (void)data;
    scan(vpi_scan(a));
    vpi_free_object(a);
    vpi_printf("  %d registers and memory words start at 0\n", count);
    return 0;
}

static int blocks(vpiHandle scope, int show)
{
    static const int shape[][2] = { { 512, 40 }, { 1024, 20 }, { 2048, 10 } };
    vpiHandle i, h, j, w;
    int total = 0;
    if ((i = vpi_iterate(vpiMemory, scope)))
        while ((h = vpi_scan(i))) {
            int depth = vpi_get(vpiSize, h), width = 0, best = 0, k, n;
            if ((j = vpi_iterate(vpiMemoryWord, h)) && (w = vpi_scan(j))) {
                width = vpi_get(vpiSize, w);
                vpi_free_object(j);
            }
            if (depth <= 32 || depth * width <= 640) continue;
            for (k = 0; k < 3; k++) {
                n = ((depth + shape[k][0] - 1) / shape[k][0]) * ((width + shape[k][1] - 1) / shape[k][1]);
                if (!best || n < best) best = n;
            }
            total += best;
            if (best >= show) vpi_printf("  %3d M20K: %d x %d, %s\n", best, depth, width, vpi_get_str(vpiFullName, h));
        }
    if ((i = vpi_iterate(vpiInternalScope, scope)))
        while ((h = vpi_scan(i))) total += blocks(h, show);
    return total;
}

static PLI_INT32 call_blocks(PLI_BYTE8 *data)
{
    vpiHandle a = vpi_iterate(vpiArgument, vpi_handle(vpiSysTfCall, NULL));
    (void)data;
    vpi_printf("  %d M20K at most in the arrays of the core\n", blocks(vpi_scan(a), 8));
    vpi_free_object(a);
    return 0;
}

static int words;

static void noise(vpiHandle scope)
{
    vpiHandle i, h, j, w;
    s_vpi_value v;
    v.format = vpiIntVal;
    if (vpi_get(vpiType, scope) == vpiModule && !strncmp(vpi_get_str(vpiDefName, scope), "jtframe_de25_", 13) &&
        (i = vpi_iterate(vpiMemory, scope)))
        while ((h = vpi_scan(i))) {
            j = vpi_iterate(vpiMemoryWord, h);
            while (j && (w = vpi_scan(j))) {
                v.value.integer = rand() >> 8;
                vpi_put_value(w, &v, NULL, vpiNoDelay);
                words++;
            }
        }
    if ((i = vpi_iterate(vpiInternalScope, scope)))
        while ((h = vpi_scan(i))) noise(h);
}

static PLI_INT32 call_noise(PLI_BYTE8 *data)
{
    vpiHandle a = vpi_iterate(vpiArgument, vpi_handle(vpiSysTfCall, NULL));
    (void)data;
    words = 0;
    noise(vpi_scan(a));
    vpi_free_object(a);
    vpi_printf("  %d words of the two-port RAMs are random\n", words);
    return 0;
}

static void fill(vpiHandle scope)
{
    vpiHandle i, h, j, w;
    s_vpi_value v;
    const char *n;
    unsigned k;
    v.format = vpiIntVal;
    if (vpi_get(vpiType, scope) == vpiModule) {
        n = vpi_get_str(vpiDefName, scope);
        if (!strncmp(n, "gold_", 5)) n += 5;
        if ((!strcmp(n, "jtframe_ram") || !strcmp(n, "jtframe_dual_ram_cen") || !strcmp(n, "jtframe_de25_tdp")) &&
            (i = vpi_iterate(vpiMemory, scope)))
            while ((h = vpi_scan(i))) {
                j = vpi_iterate(vpiMemoryWord, h);
                for (k = 0; j && (w = vpi_scan(j)); k++) {
                    v.value.integer = (int)((k * 2654435761u) >> 7);
                    vpi_put_value(w, &v, NULL, vpiNoDelay);
                    words++;
                }
            }
    }
    if ((i = vpi_iterate(vpiInternalScope, scope)))
        while ((h = vpi_scan(i))) fill(h);
}

static PLI_INT32 call_fill(PLI_BYTE8 *data)
{
    vpiHandle a = vpi_iterate(vpiArgument, vpi_handle(vpiSysTfCall, NULL));
    (void)data;
    words = 0;
    fill(vpi_scan(a));
    vpi_free_object(a);
    vpi_printf("  %d words of both boards' RAMs are filled\n", words);
    return 0;
}

static void reg(void)
{
    s_vpi_systf_data d = { vpiSysTask, 0, "$power0", call, NULL, NULL, NULL };
    s_vpi_systf_data f = { vpiSysTask, 0, "$fill", call_fill, NULL, NULL, NULL };
    vpi_register_systf(&d);
    s_vpi_systf_data b = { vpiSysTask, 0, "$blocks", call_blocks, NULL, NULL, NULL };
    s_vpi_systf_data r = { vpiSysTask, 0, "$noise", call_noise, NULL, NULL, NULL };
    vpi_register_systf(&f);
    vpi_register_systf(&r);
    vpi_register_systf(&b);
}

void (*vlog_startup_routines[])(void) = { reg, NULL };
