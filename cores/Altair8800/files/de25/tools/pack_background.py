#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""pack_background.py IN.mif OUT.mif: two 4-bit pixels per byte (even address in bits 3:0), runs written as [a..b],
then reads OUT back and compares every pixel with IN. DE25 only: an M20K is at most 2048 words deep."""
import sys,re
def mif(f):
    d={}; on=False
    for l in open(f):
        l=l.strip()
        if l.startswith('BEGIN'): on=True; continue
        if l.startswith('END'): break
        if not on or not l: continue
        a,v=l.rstrip(';').split(':'); v=int(v,16); m=re.match(r'\[(\w+)\.\.(\w+)\]',a.strip())
        lo,hi=(int(m[1],16),int(m[2],16)) if m else (int(a,16),)*2
        for i in range(lo,hi+1):
            assert i not in d; d[i]=v
    return d
src=mif(sys.argv[1]); n=len(src); assert sorted(src)==list(range(n)) and n%2==0
w=[src[2*i]|src[2*i+1]<<4 for i in range(n//2)]
with open(sys.argv[2],'w') as o:
    o.write(f'DEPTH = {len(w)};\nWIDTH = 8;\nADDRESS_RADIX = HEX;\nDATA_RADIX = HEX;\nCONTENT\nBEGIN\n')
    i=0
    while i<len(w):
        j=i
        while j+1<len(w) and w[j+1]==w[i]: j+=1
        o.write(f'{i:x} : {w[i]:02x};\n' if i==j else f'[{i:x}..{j:x}] : {w[i]:02x};\n'); i=j+1
    o.write('END;\n')
b=mif(sys.argv[2]); assert len(b)==n//2
assert all((b[i>>1]>>(4*(i&1)))&15==src[i] for i in range(n)); print('ok',n,'pixels')
