# SPDX-License-Identifier: GPL-3.0-or-later
# tb/de25/psikyo_top.sh: the inputs that an instance in the core's files leaves open, from verilator's PINMISSING lines
import re, sys
log, files, sv = sys.argv[1:4]
inputs = {}
def text(f): return re.sub(r'//[^\n]*|/\*.*?\*/', lambda m: '\n' * m.group(0).count('\n'), open(f, encoding='latin-1').read(), flags=re.S)
for f in open(files).read().split():
    for m in re.finditer(r'\bmodule\s+(\w+)(.*?)\bendmodule\b', text(f), re.S):
        names = set()
        for d in re.finditer(r'\binput\b([^;)]*?)(?=\b(?:input|output|inout)\b|[;)])', m.group(2)):
            names |= set(re.findall(r'(\w+)\s*(?=,|$)', re.sub(r'`\w+[^\n]*|\[[^\]]*\]', ' ', d.group(1).strip())))
        inputs.setdefault(m.group(1), names)
HPS = set('clk_sys HPS_BUS status_menumask ioctl_wait ioctl_upload_req ioctl_upload_index ioctl_din'.split())   # the other inputs rest at 0 inside hps_io
n = 0
for l in open(log):
    m = re.match(r"%Warning-PINMISSING: ([^:]+):(\d+):\d+: .*pin: '(\w+)'", l)
    if not m or not (m.group(1).endswith(sv) or re.match(r'(rtl/|de25/rtl/)', m.group(1))): continue
    n += 1
    t, i = text(m.group(1)).split('\n'), int(m.group(2)) - 1
    while i >= 0 and not re.match(r'\s*(%s)\b' % '|'.join(inputs), t[i]): i -= 1
    mod = re.match(r'\s*(\w+)', t[i]).group(1)
    if m.group(3) in (HPS if mod == 'hps_io' else inputs[mod]): print('%s:%s: %s has no %s' % (m.group(1), m.group(2), mod, m.group(3)))
if n < 20 or not inputs.get('hps_io'): sys.exit('psikyo_pins: read nothing')
