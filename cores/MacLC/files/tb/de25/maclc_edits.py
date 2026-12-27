# SPDX-License-Identifier: GPL-3.0-or-later
# maclc_same.py's list: for each file with more than moved declarations under MISTER_DE25, the declarations and assigns
# (removed, added) and the other tokens (removed, added) against upstream's. A changed number means a changed edit: read it with -v.
EDITS = {
    'MacLC.sv': (8, 13, 483, 91),
    'rtl/addrController_top.v': (0, 1, 0, 8),
    'rtl/ariel_ramdac.sv': (2, 2, 0, 0),
    'rtl/cd_audio.sv': (1, 1, 117, 11),
    'rtl/dataController_top.sv': (1, 0, 0, 7),
    'rtl/egret/egret_wrapper.sv': (2, 14, 101, 72),
    'rtl/fetch_cache.sv': (2, 2, 0, 0),
    'rtl/ncr5380.sv': (1, 0, 3, 9),
    'rtl/scsi.v': (1, 6, 71, 83),
    'rtl/sdram.v': (5, 8, 167, 97),
    'rtl/scc.v': (0, 0, 12, 0),
    'rtl/swim.v': (0, 0, 4, 0),
    'rtl/uart/rxuart.v': (0, 0, 0, 2),
    'rtl/uart/txuart.v': (0, 0, 0, 2),
    'rtl/vram_bram.sv': (2, 2, 0, 0),
}
FALSE_HITS = {('rtl/cd_audio.sv', 'v'), ('rtl/ncr5380.sv', 'i')}
