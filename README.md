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
is set up automatically every time the disk boots. Since v2 it also moves the
disk to the top of memory on an 800XL, protects it from BASIC, the screen and
SYSTEM RESET, and reports the free space correctly.

## Download

A prebuilt `AUTORUN.SYS` is attached to each
[release](https://github.com/michaelsternberg/xl-ramdisk/releases). Copy it
to a DOS 2.5 disk that has `DUP.SYS` on it and boot with BASIC. It works only
with DOS 2.5, and only as `AUTORUN.SYS`: it loads at `$3000-$3341` and uses a
buffer up to `$3746`, which overlaps `DUP.SYS`, so it can't be loaded from the
DOS menu with `L`.

**v2** moves the XL RAM disk out of the middle of memory, protects it, and
makes `FREE SECTORS` accurate (see below). **v1.0.0** is the plain
automation of the letter's steps, with the disk at `$4000-$7FFF`.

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

`make test` appends `test/harness.s` to `AUTORUN.SYS` as an INIT segment and
boots it twice in atari800, once as an 800XL and once as a 130XE. The harness
runs the setup, compares `D1:DUP.SYS` with `D8:DUP.SYS`, checks the memory
layout, simulates a SYSTEM RESET, opens GRAPHICS 8, tries to overfill `D8:`,
and lists `D8:`. It writes all of that to `D1:RESULT.BIN`, which
`test/check.py` verifies.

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
writes "sector 0" and the DUP.SYS directory entry, so DUP.SYS lists
as `085` sectors instead of `042`. `make test` replays this sequence to check
for it.

## Where the RAM disk lives on an 800XL

DOS 2.5's RAM disk is written for the 130XE. The 130XE has 64K of extra RAM
that appears in banks of 16K, all through one window at `$4000-$7FFF`; DOS
picks a bank by writing to PORTB (`$D301`). A stock 800XL has no extra banks,
so the bank select does nothing and every "bank" is just the same 16K of main
RAM.

DOS stores sector N at `$4000 + (N mod 128) * 128`. On an XL that causes three
problems, and v2 fixes each one:

| Problem with the unpatched RAM disk (v1) | What v2 does |
|---|---|
| The disk sits at `$4000-$7FFF`, in the middle of free RAM, where BASIC programs, screens and buffers overwrite it without any error. | Patches the sector address calculation in DOS (15 bytes at `$1496`) so the disk lives at **`$6000-$9FFF`**, directly below BASIC, and drops the useless bank select. |
| Nothing reserves that memory. | Lowers RAMTOP and RAMSIZ to `$60` and reopens the screen below the disk, so MEMTOP, `FRE(0)` and every GRAPHICS mode stay below `$6000`. |
| The OS recalculates the top of RAM on every SYSTEM RESET. | Patches DOS's own reset routine (`$1540`) to call a 55-byte hook at `$6040` that lowers RAMTOP again and reopens the screen. It lives in the space of sector 0, which DOS never uses. Because DOS's routine is patched, rather than DOSINI, this works even when RESET is pressed inside DUP. |
| Sectors 360-368 (free-sector map and directory) share memory with sectors 104-112, and DOS reports 499 free sectors. | Rewrites the free-sector map after formatting, so only the **115 sectors** that are really usable (4-103 and 113-127) are marked free. DOS reports the true free space and stops with error 162 (disk full) instead of overwriting the directory. |

Before patching, the program checks that the bytes it replaces are the ones
in DOS 2.5. If they aren't, it prints `RAMDISK: NOT DOS 2.5, D8: NOT SET UP`
and changes nothing.

On a **130XE**, or any XL with 130XE-compatible extended RAM, the program
detects the extra banks and doesn't patch anything: DOS's RAM disk works as
designed, with all 499 sectors in extended RAM and main memory untouched.

## Caveats

- **Memory:** on an 800XL, `$6000-$9FFF` (16K) belongs to `D8:`. With BASIC,
  `FRE(0)` shows about 15K instead of 32K. Programs that respect MEMTOP are
  safe; programs that ignore it and use `$6000-$9FFF` directly will corrupt
  `D8:`, and nothing reports an error.
- **Space:** 115 sectors in total. `DUP.SYS` takes 42, which leaves
  **73 sectors (~9 KB)** for your own files.
- **Power-off and cold start:** `D8:` is lost at power-off, and DOS turns
  drive 8 off again on a cold start. `AUTORUN.SYS` rebuilds it at every boot
  with only `DUP.SYS` on it. Copy anything you want to keep to `D1:` first.

## Using D8: with a cartridge assembler

Keeping source and object files on `D8:` makes loads, saves and assemblies
much faster. With a cartridge assembler such as MAC/65:

- **Source in memory:** the assembler keeps your source between MEMLO and
  MEMTOP, so on an 800XL it stays below the disk automatically. You have about
  15K less room for source than without `D8:`.
- **Assembled code:** don't assemble to memory, or load and run code, at
  `$6000-$9FFF` on an 800XL. Put it below MEMTOP (about `$5C00` with a text
  screen), above the end of your source.
- **Programs you test:** graphics screens opened through the OS are placed
  below the disk. Player/missile graphics, display lists and buffers at fixed
  addresses in `$6000-$9FFF` will corrupt `D8:`.
- **Workflow:** keep master copies on `D1:`, copy the source you're working
  on to `D8:`, and save it back to `D1:` when you're done.
