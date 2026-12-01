#!/usr/bin/env python3
"""Check RESULT.BIN written by test/harness.s against the host DUP.SYS."""
import sys
res = open(sys.argv[1], 'rb').read()
dup = open(sys.argv[2], 'rb').read()
w = lambda o: res[o] | res[o + 1] << 8
want = (len(dup), sum(dup) & 0xFFFF)
listing = res[16:].split(b'\0')[0].replace(b'\x9b', b'\n').decode('latin1')
checks = [
    ("AUTORUN ran once",          res[0] == 1),
    ("DRVBYT bit 7 set (1802)",   res[1] & 0x80 != 0),
    ("$153F == '8' (5439)",       res[2] == ord('8')),
    ("D1:DUP.SYS len/sum",        (w(3), w(5)) == want),
    ("D8:DUP.SYS len/sum",        (w(7), w(9)) == want),
    ("D8: lists DUP.SYS 042",     "DUP     SYS 042" in listing),
    ("DOS-entry replay left D8: alone", res[12] == 0),
]
print(listing.rstrip())
ok = True
for name, passed in checks:
    print(("PASS " if passed else "FAIL ") + name)
    ok &= passed
sys.exit(0 if ok else 1)
