## XLRAMDISK - DOS 2.5 RAM disk (D8:) for the 800XL, as AUTORUN.SYS

CA65    ?= ca65
LD65    ?= ld65
# DOS 2.5 master disk image (not in the repo: it is Atari's copyrighted
# software).  DOS.SYS and DUP.SYS are taken from it; dir2atr -b Dos25 only
# supplies the boot sectors.  Override with: make atr DOSATR=/path/to/dos25.atr
# (or export DOSATR).  Paths with spaces are fine.
DOSATR  ?= DOS_25.atr

BUILD   := build
DISK    := $(BUILD)/disk
TARGET  := AUTORUN.SYS
ATR     := xlramdisk.atr
# Private copy of $(DOSATR): lets make track it even when the path has spaces,
# and rebuilds the disk whenever a different DOS image is supplied.
DOSIMG  := $(BUILD)/dos25.atr

.PHONY: all atr run test clean FORCE

all: $(TARGET)

$(BUILD)/xlramdisk.o: src/xlramdisk.s | $(BUILD)
	$(CA65) -t atari -l $(BUILD)/xlramdisk.lst -o $@ $<

$(TARGET): $(BUILD)/xlramdisk.o atari-autorun.cfg
	$(LD65) -C atari-autorun.cfg -m $(BUILD)/xlramdisk.map -o $@ $<

$(BUILD):
	mkdir -p $@

$(DOSIMG): FORCE | $(BUILD)
	@if [ ! -f "$(DOSATR)" ]; then \
	  echo "Missing DOS 2.5 disk image '$(DOSATR)'." >&2; \
	  echo "Put a DOS 2.5 master disk (with DOS.SYS and DUP.SYS) there," >&2; \
	  echo "or run: make atr DOSATR=/path/to/dos25.atr" >&2; \
	  exit 1; \
	fi
	@cmp -s "$(DOSATR)" $@ || { cp "$(DOSATR)" $@ && echo "Using DOS image: $(DOSATR)"; }

atr: $(ATR)

$(ATR): $(TARGET) $(DOSIMG)
	rm -rf $(DISK) && mkdir -p $(DISK)
	atr $(DOSIMG) get dos.sys $(DISK)/DOS.SYS
	atr $(DOSIMG) get dup.sys $(DISK)/DUP.SYS
	cp $(TARGET) $(DISK)/AUTORUN.SYS
	rm -f $@
	dir2atr -b Dos25 720 $@ $(DISK)

run: $(ATR)
	atari800 -xl -basic $(ATR)

# Headless emulator test: AUTORUN.SYS + test/harness.s (INIT segment) writes
# D1:RESULT.BIN, which test/check.py verifies.
TDIR := $(BUILD)/test
test: $(ATR)
	rm -rf $(TDIR) && mkdir -p $(TDIR)/disk
	$(CA65) -o $(TDIR)/harness.o test/harness.s
	$(LD65) -C atari-autorun.cfg -S 0x3800 -o $(TDIR)/harness.xex $(TDIR)/harness.o
	cp $(DISK)/DOS.SYS $(DISK)/DUP.SYS $(TDIR)/disk/
	cat $(TARGET) $(TDIR)/harness.xex > $(TDIR)/disk/AUTORUN.SYS
	dir2atr -b Dos25 720 $(TDIR)/test.atr $(TDIR)/disk >/dev/null
	grep -vE '^CARTRIDGE_' $(HOME)/.atari800.cfg > $(TDIR)/a8.cfg || true
	SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout 30 atari800 \
	  -config $(TDIR)/a8.cfg -no-autosave-config -xl -basic -nosound -turbo \
	  $(TDIR)/test.atr >$(TDIR)/emu.log 2>&1 || true   # timeout ends it
	atr $(TDIR)/test.atr get result.bin $(TDIR)/result.bin
	python3 test/check.py $(TDIR)/result.bin $(DISK)/DUP.SYS

clean:
	rm -rf $(BUILD) $(TARGET) $(ATR)
