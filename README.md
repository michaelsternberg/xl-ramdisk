# XLRAMDISK

## Overview

In the Reader Comment section of
[*A.N.A.L.O.G. Computing* issue #35](https://archive.org/details/analog-computing-magazine-35/page/n5/mode/1up)
(October 1985), reader Larry Nocella described how to use the Atari DOS 2.5
RAM disk (`D8:`), which was written for the 130XE, on a stock 64K **800XL**.
After booting DOS 2.5 with BASIC, you:

1. `POKE 1802,PEEK(1802)+128`, then go to DOS
2. Binary load `RAMDISK.COM`
3. Format drive 8
4. Write DOS files to drive 8
5. Delete `D8:DOS.SYS` (optional, to save space)
6. Back in BASIC, `POKE 5439,56`

After that, DOS loads `DUP.SYS` from `D8:`, so typing `DOS` brings up the menu
instantly.

The original letter:

[![Larry Nocella, "RAMDISK for the 800XL", Reader Comment, A.N.A.L.O.G. Computing #35](docs/analog35-reader-comment.png)](https://archive.org/details/analog-computing-magazine-35/page/n5/mode/1up)

XLRAMDISK encapsulates all of those steps in one `AUTORUN.SYS`, so the RAM disk
is set up automatically every time the disk boots.

## Download

A prebuilt `AUTORUN.SYS` is attached to each
[release](https://github.com/michaelsternberg/xl-ramdisk/releases). Copy it
to a DOS 2.5 disk that has `DUP.SYS` on it and boot with BASIC. It works only
with DOS 2.5, and only as `AUTORUN.SYS`: it loads at `$3000-$35B3`, which
overlaps `DUP.SYS`, so it can't be loaded from the DOS menu with `L`.

## Building

### Requirements

|Requirement|Description|Found at|
|-----------|-----------|--------|
| Atari DOS 2.5| `.atr` image with `DOS.SYS` and `DUP.SYS` (`make atr`/`run`/`test`) | Your own copy of the software |
| `ca65`/`ld65`|6502 Assembler |https://github.com/cc65/cc65 |
| `atr` | Extracts files from the DOS 2.5 image (`make atr`/`run`/`test`) |https://github.com/jhallen/atari-tools |
| `dir2atr` | Utility to create an `.atr` image (`make atr`/`run`/`test`) |https://github.com/HiassofT/AtariSIO |
| `atari800`| Atari 8-bit Emulator (`make run`/`test`) | https://github.com/atari800/atari800 |
| `python3` | Checks the test results (`make test`) | |

Building `AUTORUN.SYS` alone (`make`) needs only `ca65`/`ld65`.

The DOS 2.5 image is not included because DOS 2.5 is Atari's copyrighted
software. Put your copy in this directory as `DOS_25.atr` (it is
git-ignored), or add `DOSATR=/path/to/dos25.atr` to any `make` command.
`DOS.SYS` and `DUP.SYS` are copied from it; `dir2atr -b Dos25` only supplies
the boot sectors.

### Commands

|Command|Description|
|-------|-----------|
|`make`   | Generates AUTORUN.SYS (Loads @ $3000)|
|`make atr`| Generates `xlramdisk.atr` (bootable DOS 2.5 + `AUTORUN.SYS`)|
|`make run`    | Boots `xlramdisk.atr` in atari800 emulator|
|`make test`|Runs headless emulator test (see `test/`)|

`make test` appends `test/harness.s` to `AUTORUN.SYS` as an INIT segment. The
harness runs the setup, checks `$070A`/`$153F`, compares the length and checksum
of `D1:DUP.SYS` with `D8:DUP.SYS`, and lists `D8:`. It writes all of that to
`D1:RESULT.BIN`, which `test/check.py` verifies.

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
4-103 (**100 sectors**, about 12.5 KB) are safe; sector 104 is the
free-sector map itself, and from there on a file overwrites the directory.
(The letter's "around 101" and the boot message's "about 101" are
approximate.) DOS still reports 499 free (457 after `DUP.SYS`)
because it thinks it is on a 130XE.

## Caveats

- **The RAM disk shares `$4000-$7FFF` with everything else.** Any program,
  screen or buffer in that range overwrites `D8:`, and nothing reports an error.
- **Space:** 100 safe sectors in total. `DUP.SYS` takes 42, which leaves
  **58 sectors (~7 KB)** for your own files. DOS doesn't know about this
  limit, so it won't stop you from going past it.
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
