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

## Where the RAM disk lives, and why it's in the middle of memory

DOS 2.5's RAM disk is written for the 130XE. The 130XE has 64K of extra RAM
that appears in banks of 16K, all through one window at `$4000-$7FFF`; DOS
picks a bank by writing to PORTB (`$D301`). A stock 800XL has no extra banks,
so the bank select does nothing and every "bank" is just the ordinary main
RAM at `$4000-$7FFF`.

Sector N is stored at `$4000 + (N mod 128) * 128`. Sectors 360-368 (the
free-sector map and directory) therefore land at `$7400-$7C7F`, the same place
as sectors 104-112. Files are given sectors from 4 upward, so only sectors
4-104 (about **101 sectors**, roughly 12.6 KB) are safe before a file starts
overwriting the directory. DOS still reports 499 free (457 after `DUP.SYS`)
because it thinks it is on a 130XE.

## Caveats

- **The RAM disk shares `$4000-$7FFF` with everything else.** Any program,
  screen or buffer in that range overwrites `D8:`, and nothing reports an error.
- **Space:** about 101 sectors in total. `DUP.SYS` takes 42, which leaves
  about **59 sectors (~7 KB)** for your own files.
- **Power-off and cold start:** `D8:` is lost at power-off, and DOS turns
  drive 8 off again on a cold start. `AUTORUN.SYS` rebuilds it at every boot
  with only `DUP.SYS` on it. Copy anything you want to keep to `D1:` first.

## Using D8: with a cartridge assembler

Keeping source and object files on `D8:` makes loads, saves and assemblies
much faster. With a cartridge assembler such as MAC/65:

- **Source in memory:** the assembler keeps your source in RAM, starting low
  and growing upward. Once it gets past `$4000` it starts overwriting `D8:`.
  Small programs are fine; with big ones, keep an eye on where the source ends.
- **Assembled code:** don't assemble to memory, or load and run code, at
  `$4000-$7FFF`. Put code below `$4000` or at `$8000` and above.
  `$8000-$9BFF` is free with a cartridge in.
- **Programs you test:** graphics screens, player/missile graphics and buffers
  in `$4000-$7FFF` will corrupt `D8:` too.
- **Workflow:** keep master copies on `D1:`, copy the source you're working
  on to `D8:`, and save it back to `D1:` when you're done.

## Building

Needs `ca65`/`ld65` (cc65), plus `atr`, `dir2atr` and `atari800` for the disk image and emulator targets.

The disk image and test targets also need a DOS 2.5 master disk image, which
is not included because DOS 2.5 is Atari's copyrighted software. Put it in
this directory as `DOS_25.atr` (it is git-ignored), or pass its location with
`make atr DOSATR=/path/to/dos25.atr`. `DOS.SYS` and `DUP.SYS` are copied from
it; `dir2atr -b Dos25` only supplies the boot sectors.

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
