# XLRAMDISK

An `AUTORUN.SYS` for Atari DOS 2.5 that turns on the 130XE RAM disk (`D8:`) on a
stock 64K **800XL** and puts `DUP.SYS` on it, so the DOS menu loads instantly.

It automates a reader tip by Larry Nocella in *A.N.A.L.O.G. Computing* #35
(Oct 1985):

1. `POKE 1802,PEEK(1802)+128`, then go to DOS
2. Binary load `RAMDISK.COM`
3. Format drive 8
4. Write DOS files to drive 8
5. Delete `D8:DOS.SYS`
6. Back in BASIC, `POKE 5439,56`

## What the program actually does

Disassembling DOS 2.5's `RAMDISK.COM` shows that on an XL its 130XE memory test
fails. All it then does is `JSR $07E0` (DOS re-init), and that is what activates
`D8:` once bit 7 of 1802 (`$070A`) is set. So `RAMDISK.COM` isn't needed:

| Step | Code |
|---|---|
| enable drive 8 | `$070A \|= $80`, `JSR $07E0` |
| format | `XIO 254,#1,0,0,"D8:"` |
| write DOS / delete DOS.SYS | copy `D1:DUP.SYS` → `D8:DUP.SYS` via CIO |
| `POKE 5439,56` | `$153F = '8'` (drive digit of DOS's `D1:DUP.SYS` string; `RAMDISK.COM` writes the same byte) |

If bit 7 of `$070A` is already set, the program does nothing.

After the copy, the program opens and closes `D8:DUP.SYS` for reading on
IOCB #2. This is needed because of how DOS 2.5 behaves when you type `DOS`:
it tries to open `D8:MEM.SAV` on IOCB #2 and then closes IOCB #2 even though
that open failed. The file system then acts on whatever state the last file
written through IOCB #2 left behind. Without the extra open/close, that close
writes "sector 0" (`$4000`) and the DUP.SYS directory entry, so DUP.SYS lists
as `085` sectors instead of `042`. `make test` replays this sequence to check
for it.

## Caveats (from the original letter)

- With no real XE banks, the RAM disk sits in main memory at `$4000-$7FFF`.
  Only about **101 sectors** are safe, even though DOS reports 499 free (457
  after `DUP.SYS`). Programs that use `$4000-$7FFF` will corrupt the RAM disk.
- The RAM disk is lost at power-off. `AUTORUN.SYS` rebuilds it at every boot.

## Building

Needs `ca65`/`ld65` (cc65), plus `atr`, `dir2atr` and `atari800` for the disk image and emulator targets.

```
make          # AUTORUN.SYS (loads at $3000-$3197)
make atr      # xlramdisk.atr: bootable DOS 2.5 + AUTORUN.SYS
make run      # boot it in atari800 as an 800XL with BASIC
make test     # headless emulator test (see test/)
```

`make test` appends `test/harness.s` to `AUTORUN.SYS` as an INIT segment. The
harness runs the setup, checks `$070A`/`$153F`, compares the length and checksum
of `D1:DUP.SYS` with `D8:DUP.SYS`, and lists `D8:`. It writes all of that to
`D1:RESULT.BIN`, which `test/check.py` verifies.
