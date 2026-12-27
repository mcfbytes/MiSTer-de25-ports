#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25 build's menu string, evaluated by the language's rule (both arms of ?: take the longer one's width, the
# shorter gets zero bytes in front) with PCXT-EGA_DE25.qsf's macros. Main stops reading at the first zero byte: exit 1 on one.
# usage: python3 -I tb/de25/pcxtega_confstr.py [--serial] [--text]   (--serial: as if PCXT_DE25_NO_UART were not set)
import os
import re
import sys
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'../..')
M=dict(re.findall(r'^\s*set_global_assignment -name VERILOG_MACRO "(\w+)=(\d+)"',open(ROOT+'/PCXT-EGA_DE25.qsf').read(),re.M))
if '--serial' in sys.argv: M.pop('PCXT_DE25_NO_UART')
M['SYS_LW_CAPS']='"AXI:40000:80000:LW,",'
L=open(ROOT+'/PCXT-EGA.sv').read().split('\n')
out=[];st=[]
i=0
while 'wire forced_scandoubler;' not in L[i]:
    l=L[i]; i+=1
    s=l.strip()
    m=re.match(r'`(ifndef|ifdef|else|endif)\b\s*(\w+)?',s)
    if m:
        k=m[1]
        if k=='ifdef': st.append(m[2] in M)
        elif k=='ifndef': st.append(m[2] not in M)
        elif k=='else': st[-1]=not st[-1]
        else: st.pop()
        continue
    if not all(st): continue
    m=re.match(r'`define\s+(\w+)\s+(.*)',s)
    if m: M[m[1]]=m[2]; continue
    if s.startswith('`include'): continue
    out.append(re.sub(r'//.*','',l) if '"' not in l.split('//')[0] or l.split('//')[0].count('"')%2==0 else l)
T='\n'.join(out)
M['BUILD_DATE']='"261117"'
for _ in range(6): T=re.sub(r'`(\w+)',lambda m:M[m[1]],T)
env={}
def tok(e): return re.findall(r'"(?:\\.|[^"\\])*"|\d+\'[bdh][0-9a-fA-F]+|\d+|\w+|&&|\|\||!=|==|[-+!?:{}(),]',e)
class P:
    def __init__(s,t): s.t=t;s.i=0
    def pk(s): return s.t[s.i] if s.i<len(s.t) else None
    def nx(s): s.i+=1; return s.t[s.i-1]
    def tern(s):
        c=s.bin(0)
        if s.pk()=='?':
            s.nx(); a=s.tern(); assert s.nx()==':'; b=s.tern()
            if isinstance(a,bytes):
                if a==b'':a=b'\0'
                if b==b'':b=b'\0'
                r=a if c else b; return r.rjust(max(len(a),len(b)),b'\0')
            return a if c else b
        return c
    ops=[['||'],['&&'],['!=','=='],['+','-']]
    def bin(s,l):
        if l==4: return s.un()
        a=s.bin(l+1)
        while s.pk() in s.ops[l]:
            o=s.nx(); b=s.bin(l+1)
            a={'||':lambda:bool(a or b),'&&':lambda:bool(a and b),'!=':lambda:a!=b,'==':lambda:a==b,'+':lambda:a+b,'-':lambda:a-b}[o]()
        return a
    def un(s):
        t=s.nx()
        if t=='!': return not s.un()
        if t=='(':
            v=s.tern(); assert s.nx()==')'; return v
        if t=='{':
            r=b''
            while True:
                r+=s.tern()
                x=s.nx()
                if x=='}': return r
        if t[0]=='"':
            return t[1:-1].replace('\\n','\n').encode()
        if "'" in t:
            w,v=t.split("'"); return int(v[1:],{'b':2,'d':10,'h':16}[v[0]])
        if t.isdigit(): return int(t)
        return env[t]
for m in re.finditer(r'localparam\s+(?:bit|integer|\[7:0\])?\s*(\w+)\s*=\s*((?:"(?:\\.|[^"\\])*"|[^;"])*);',T):
    try: env[m[1]]=P(tok(m[2])).tern()
    except Exception as e: print('skip',m[1],repr(e))
c=env['CONF_STR']; z=[i for i,b in enumerate(c) if b==0]
empty = [k for k, v in env.items() if v == b'']
print('%d bytes, %d zero, first field %s' % (len(c), len(z), c.split(b';h')[0].decode()))
if empty: print('empty strings (one zero byte each where concatenated): ' + ' '.join(empty))
for i in z: print('zero byte at %d, before %s' % (i, c[i + 1:i + 41]))
if '--text' in sys.argv: print(c.replace(b';', b';\n').decode())
print('pcxtega_confstr: ' + ('FAILED' if z or empty else 'PASSED'))
sys.exit(bool(z or empty))
