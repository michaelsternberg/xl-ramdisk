#!/usr/bin/env python3
"""Check RESULT.BIN written by test/harness.s against the host DUP.SYS.

usage: check.py RESULT.BIN DUP.SYS xl|xe
"""
import sys
res = open(sys.argv[1], 'rb').read()
dup = open(sys.argv[2], 'rb').read()
mode = sys.argv[3]
w = lambda o: res[o] | res[o + 1] << 8
want = (len(dup), sum(dup) & 0xFFFF)
listing = res[32:].split(b'\0')[0].replace(b'\x9b', b'\n').decode('latin1')
checks = [
    ("AUTORUN ran once",          res[0] == 1),
    ("DRVBYT bit 7 set (1802)",   res[1] & 0x80 != 0),
    ("$153F == '8' (5439)",       res[2] == ord('8')),
    ("D1:DUP.SYS len/sum",        (w(3), w(5)) == want),
    ("D8:DUP.SYS len/sum",        (w(7), w(9)) == want),
    ("D8: lists DUP.SYS 042",     "DUP     SYS 042" in listing),
    ("$5000 untouched",           res[14] == 0x5A),
    ("$4400 untouched",           res[15] == 0xA5),
]
if mode == 'xl':
    checks += [
        ("RAMTOP == $60",                   res[13] == 0x60),
        ("MEMTOP below $6000",              res[17] < 0x60),
        ("directory at $9480",              res[16] == 0x42),
        ("DOS-entry replay left D8: alone", res[12] == 0),
        ("overfill stops with error 162",   res[18] == 162),
        ("RESET: RAMTOP back to $60",       res[19] == 0x60),
        ("RESET: MEMTOP below $6000",       res[20] < 0x60),
        ("GR.8/GR.0 left reset hook alone", res[21] == 0xA9),
        ("D8: full: 000 free sectors",      "000 FREE SECTORS" in listing),
    ]
else:
    checks += [
        ("RAMTOP unchanged ($A0)",          res[13] == 0xA0),
        ("10000-byte write succeeds",       res[18] == 1),
        ("RESET: RAMTOP stays $A0",         res[19] == 0xA0),
        ("377 free (499 - 42 - 80)",        "377 FREE SECTORS" in listing),
    ]
print(f"[{mode}]")
print(listing.rstrip())
ok = True
for name, passed in checks:
    print(("PASS " if passed else "FAIL ") + name)
    ok &= passed
sys.exit(0 if ok else 1)
