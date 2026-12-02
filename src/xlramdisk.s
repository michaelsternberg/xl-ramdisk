; ---------------------------------------------------------------------------
; XLRAMDISK - AUTORUN.SYS that enables the DOS 2.5 RAM disk (D8:) on a
; stock 64K Atari 800XL.
;
; Automates the tip by Larry Nocella, A.N.A.L.O.G. Computing #35 (Oct 1985):
;   POKE 1802,PEEK(1802)+128 / load RAMDISK.COM / format D8: /
;   write DOS to D8: / delete D8:DOS.SYS / POKE 5439,56
;
; DOS 2.5 already contains the RAM disk driver; it only needs bit 7 of
; DRVBYT set and a DOS re-init.  This program does that, formats D8:,
; copies D1:DUP.SYS to D8:, and points DOS at D8:DUP.SYS.
;
; On a 130XE (or any machine with PORTB extended RAM) that's all: D8: uses
; the extra banks and all 499 sectors are real.
;
; On a stock XL there are no banks, so DOS's RAM disk lands in main RAM.
; Version 2 makes that safe:
;   - patches DOS's sector-address code so the disk lives at $6000-$9FFF,
;     just under BASIC, instead of $4000-$7FFF in the middle of free RAM;
;   - lowers RAMTOP/RAMSIZ to $60, so the screen, BASIC and anything else
;     that respects MEMTOP stays below the disk, and hooks DOS's reset code
;     so that's redone after every SYSTEM RESET;
;   - rewrites the free-sector map (VTOC) so DOS only uses the 115 sectors
;     that don't overlap the directory, and reports the real free space.
; ---------------------------------------------------------------------------

; --- DOS 2.5 locations ------------------------------------------------------
DRVBYT  = $070A         ; 1802: drive bitmap, bit 7 = drive 8
DOSINIT = $07E0         ; DOS re-initialisation (allocates drive buffers)
DUPDRV  = $153F         ; 5439: drive digit of "D1:DUP.SYS" inside DOS.SYS
SECADR  = $1496         ; RAM disk driver: bank select + sector address code
SECLEN  = 15            ; bytes replaced at SECADR
DOSRST  = $1540         ; DOS's DOSINI routine, run on every SYSTEM RESET
RSTLEN  = 5             ; bytes replaced at DOSRST (LDA #0 / STA $159E)

; --- RAM disk layout on an XL ----------------------------------------------
; Sector N is at RDBASE*256 + (N mod 128)*128 (DOS 2.5 uses RDBASE = $40).
RDBASE  = $60           ; disk at $6000-$9FFF
VTOC    = RDBASE*256 + 104*128  ; sector 360 (360 mod 128 = 104): $9400
XLFREE  = 115           ; usable sectors: 4-103 and 113-127
; The reset hook lives in sector 0's slot, which DOS never uses.  The first
; 64 bytes are skipped: the OS screen clear can run past RAMTOP.
HOOK    = RDBASE*256 + 64       ; $6040

; --- OS / hardware ----------------------------------------------------------
RAMTOP  = $6A           ; top of RAM (page); the screen goes just below it
RAMSIZ  = $02E4         ; RAMTOP is reset from this on SYSTEM RESET
PORTB   = $D301         ; XL/XE memory control; bits 2-4 select XE banks
XETEST  = $4000         ; any address in the XE bank window ($4000-$7FFF)

; --- CIO --------------------------------------------------------------------
CIOV    = $E456         ; CIO: X = IOCB*16; status in Y, N set on error
ICCOM   = $0342         ; IOCB command
ICSTA   = $0343         ; IOCB status
ICBAL   = $0344         ; IOCB buffer address lo
ICBAH   = $0345         ; IOCB buffer address hi
ICBLL   = $0348         ; IOCB buffer length lo (bytes transferred on return)
ICBLH   = $0349         ; IOCB buffer length hi
ICAX1   = $034A         ; IOCB aux 1 (open mode: 4 read, 8 write)
ICAX2   = $034B         ; IOCB aux 2

C_OPEN  = $03
C_GETCH = $07           ; get characters (binary read)
C_PUTCH = $0B           ; put characters (binary write)
C_CLOSE = $0C
C_PUTREC= $09           ; put record (text line ending in EOL)
C_FORMAT= $FE           ; XIO 254: format disk

IOCB0   = $00           ; E: (screen editor), always open
IOCB1   = $10
IOCB2   = $20

EOL     = $9B           ; ATASCII end of line
EOFERR  = $88           ; CIO status 136: end of file

BUFSIZE = 1024          ; copy buffer size

; --- Atari executable (XEX) headers -----------------------------------------
        .segment "EXEHDR"
        .word   $FFFF                   ; binary file marker

        .segment "MAINHDR"
        .word   __MAIN_START__          ; load start
        .word   __BSS_LOAD__ - 1        ; load end (BSS is not in the file)

        .segment "RUNHDR"
        .word   $02E0                   ; RUNAD: DOS jumps here after loading
        .word   $02E1

        .segment "RUNAD"
        .word   start

        .import __MAIN_START__, __BSS_LOAD__

; ---------------------------------------------------------------------------
        .segment "CODE"

start:
        ; Already set up (DOS re-entered us, or warm restart)? Do nothing.
        LDA     DRVBYT
        BPL     setup                   ; bit 7 clear: drive 8 not enabled yet
        RTS
setup:
        ; Extended RAM? Then DOS's RAM disk works as designed: no patches.
        JSR     xetest
        STA     isxe
        BNE     enable                  ; 130XE: skip the XL changes

        ; XL: check the DOS code we patch is what we expect
        LDX     #SECLEN-1
@chk:   LDA     SECADR,X
        CMP     secold,X
        BNE     baddos                  ; not the DOS 2.5 we know: give up
        DEX
        BPL     @chk
        LDX     #RSTLEN-1
@chk2:  LDA     DOSRST,X
        CMP     rstold,X
        BNE     baddos
        DEX
        BPL     @chk2

        ; Move the RAM disk from $4000 to RDBASE*256
        LDX     #SECLEN-1
@pat:   LDA     secnew,X
        STA     SECADR,X
        DEX
        BPL     @pat

        ; Install the reset hook and point DOS's reset code at it
        LDX     #HOOKLEN-1
@hk:    LDA     hookimg,X
        STA     HOOK,X
        DEX
        BPL     @hk
        LDX     #RSTLEN-1
@rst:   LDA     rstnew,X
        STA     DOSRST,X
        DEX
        BPL     @rst

        ; Reserve the disk's memory now: same code the hook runs on reset
        JSR     protect
        JMP     enable

baddos: LDA     #<dosmsg
        LDY     #>dosmsg
        JMP     print                   ; leave everything untouched

enable:
        ; 1. POKE 1802,PEEK(1802)+128 and re-init DOS (what RAMDISK.COM does)
        LDA     DRVBYT
        ORA     #$80                    ; add drive 8
        STA     DRVBYT
        JSR     DOSINIT                 ; DOS sets up the D8: RAM disk handler

        ; 2. Format D8:  (XIO 254,#1,0,0,"D8:")
        LDX     #IOCB1
        JSR     close                   ; make sure IOCB #1 is free
        JMP     format
err1:   JMP     error                   ; trampoline for out-of-range branches
format: LDX     #IOCB1
        LDA     #C_FORMAT
        STA     ICCOM,X
        LDA     #<d8name                ; "D8:"
        STA     ICBAL,X
        LDA     #>d8name
        STA     ICBAH,X
        LDA     #0
        STA     ICAX1,X
        STA     ICAX2,X
        JSR     CIOV                    ; writes empty VTOC and directory
        BMI     err1

        ; XL: mark only the safe sectors free in the new VTOC
        LDA     isxe
        BNE     copy                    ; 130XE: all 499 sectors are real
        JSR     fixvtoc

copy:
        ; 3. Copy D1:DUP.SYS -> D8:DUP.SYS
        ; Open the source on IOCB #1 for reading
        LDX     #IOCB1
        LDA     #<srcname
        LDY     #>srcname
        JSR     setname
        LDA     #4                      ; read
        STA     ICAX1,X
        JSR     open
        BMI     err1

        ; Open the destination on IOCB #2 for writing
        LDX     #IOCB2
        JSR     close                   ; make sure IOCB #2 is free
        LDX     #IOCB2
        LDA     #<dstname
        LDY     #>dstname
        JSR     setname
        LDA     #8                      ; write
        STA     ICAX1,X
        JSR     open
        BMI     err1

        ; Read up to BUFSIZE bytes; the last read returns status $88 (EOF)
        ; along with whatever bytes were left
copyloop:
        LDX     #IOCB1
        LDA     #C_GETCH
        JSR     setbuf
        JSR     CIOV
        STY     rdstat                  ; remember status for after the write
        BPL     @write                  ; read OK
        CPY     #EOFERR
        BNE     error                   ; a real read error
@write:
        ; write however many bytes were actually read
        LDA     ICBLL+IOCB1             ; bytes read (lo)
        ORA     ICBLH+IOCB1             ; ... or (hi)
        BEQ     @eof                    ; nothing read: skip the write
        LDX     #IOCB2
        LDA     ICBLL+IOCB1             ; write length = bytes read
        STA     ICBLL,X
        LDA     ICBLH+IOCB1
        STA     ICBLH,X
        LDA     #C_PUTCH
        STA     ICCOM,X
        LDA     #<buffer
        STA     ICBAL,X
        LDA     #>buffer
        STA     ICBAH,X
        JSR     CIOV
        BMI     error
@eof:
        LDA     rdstat
        BPL     copyloop                ; not EOF yet: read the next block

        ; Close both files (closing the destination writes its last sector)
        LDX     #IOCB2
        JSR     close
        BMI     error
        LDX     #IOCB1
        JSR     close

        ; Leave IOCB #2's FMS file state "read", not "write".  When DOS is
        ; entered it tries to open D8:MEM.SAV on IOCB #2 and then closes it
        ; even though the open failed; DOS 2.5's FMS then acts on the stale
        ; write state from our copy, writing "sector 0" and the directory
        ; entry (DUP.SYS shows 085 sectors).  A read open/close on IOCB #2
        ; makes that later close harmless.
        LDX     #IOCB2
        LDA     #<dstname
        LDY     #>dstname
        JSR     setname
        LDA     #4                      ; read
        STA     ICAX1,X
        JSR     open
        LDX     #IOCB2
        JSR     close

        ; 4. POKE 5439,56 - DOS now loads DUP.SYS (and MEM.SAV) from D8:
        LDA     #'8'
        STA     DUPDRV                  ; "D1:DUP.SYS" becomes "D8:DUP.SYS"

        ; Tell the user which kind of RAM disk they got, then return to DOS
        LDA     #<xlmsg
        LDY     #>xlmsg
        LDX     isxe
        BEQ     @say
        LDA     #<xemsg
        LDY     #>xemsg
@say:   JSR     print
done:
        RTS

; --- error: print "RAMDISK ERROR nnn" (Y = CIO status) ---------------------
error:
        TYA
        PHA                             ; save the status code
        LDX     #IOCB1
        JSR     close
        LDX     #IOCB2
        JSR     close
        PLA
        ; Convert A to three decimal digits in errnum
        LDX     #0                      ; hundreds count
@h:     CMP     #100
        BCC     @t                      ; below 100: hundreds done
        SBC     #100                    ; (carry is set from CMP)
        INX
        BNE     @h                      ; always taken
@t:     PHA                             ; save remainder
        TXA
        ORA     #'0'                    ; to ASCII digit
        STA     errnum
        PLA
        LDX     #0                      ; tens count
@tl:    CMP     #10
        BCC     @u                      ; below 10: tens done
        SBC     #10
        INX
        BNE     @tl                     ; always taken
@u:     ORA     #'0'                    ; A = units digit
        STA     errnum+2
        TXA
        ORA     #'0'
        STA     errnum+1
        LDA     #<errmsg
        LDY     #>errmsg
        JMP     print                   ; print returns to our caller

; --- xetest: A = $FF if PORTB extended RAM exists, else 0 -------------------
; Writes one value to $4000 in main RAM and another to $4000 in XE bank 0.
; With real banks the main RAM value survives; on a stock XL the second
; write lands in main RAM too.  Both original bytes are put back.
xetest:
        PHP
        SEI                             ; no interrupts while banks move
        LDA     PORTB
        STA     pbsave
        ORA     #$10                    ; bit 4 set: CPU sees main RAM
        STA     PORTB
        LDA     XETEST
        STA     mainsave
        LDA     #$55
        STA     XETEST                  ; main RAM marker
        LDA     pbsave
        AND     #$E3                    ; bit 4 clear, bank 0
        STA     PORTB
        LDA     XETEST
        STA     banksave
        LDA     #$AA
        STA     XETEST                  ; bank 0 marker (main RAM on an XL)
        LDA     pbsave
        ORA     #$10
        STA     PORTB                   ; back to main RAM
        LDY     #0                      ; result: assume no banks
        LDA     XETEST
        CMP     #$55
        BNE     @restore                ; marker overwritten: stock XL
        DEY                             ; Y = $FF: extended RAM
        LDA     pbsave
        AND     #$E3
        STA     PORTB
        LDA     banksave
        STA     XETEST                  ; restore the bank byte
        LDA     pbsave
        ORA     #$10
        STA     PORTB
@restore:
        LDA     mainsave
        STA     XETEST                  ; restore the main RAM byte
        LDA     pbsave
        STA     PORTB                   ; PORTB exactly as we found it
        PLP                             ; interrupts as they were
        TYA
        RTS

; --- fixvtoc: XL only, rewrite the freshly formatted VTOC ------------------
; DOS's format marks 499 sectors free.  On an XL every sector N shares
; memory with N+128, N+256 and N+384, and sectors 104-112 share memory with
; the VTOC and directory (360-368).  Mark only 4-103 and 113-127 free.
fixvtoc:
        LDA     #<XLFREE
        STA     VTOC+1                  ; total sectors
        STA     VTOC+3                  ; free sectors
        LDA     #>XLFREE
        STA     VTOC+2
        STA     VTOC+4
        LDX     #63                     ; bitmap: 64 bytes, sectors 0-511
@bm:    LDA     #0                      ; default: in use
        CPX     #16
        BCS     @put                    ; sectors 128 and up: in use
        LDA     vtocmap,X
@put:   STA     VTOC+10,X
        DEX
        BPL     @bm
        RTS

; --- helpers ----------------------------------------------------------------
; setname: X = IOCB, A/Y = filename address
setname:
        STA     ICBAL,X
        TYA
        STA     ICBAH,X
        LDA     #0
        STA     ICAX2,X
        RTS

; open: X = IOCB, with name and ICAX1 already set
open:
        LDA     #C_OPEN
        STA     ICCOM,X
        JMP     CIOV                    ; CIO returns to our caller

; close: X = IOCB (closing an unused IOCB is harmless)
close:
        LDA     #C_CLOSE
        STA     ICCOM,X
        JMP     CIOV

; setbuf: X = IOCB, A = command; point at buffer with BUFSIZE length
setbuf:
        STA     ICCOM,X
        LDA     #<buffer
        STA     ICBAL,X
        LDA     #>buffer
        STA     ICBAH,X
        LDA     #<BUFSIZE
        STA     ICBLL,X
        LDA     #>BUFSIZE
        STA     ICBLH,X
        RTS

; print: A/Y = EOL-terminated message, written to E: via IOCB #0
print:
        LDX     #IOCB0
        STA     ICBAL,X
        TYA
        STA     ICBAH,X
        LDA     #<120                   ; max length; stops at EOL
        STA     ICBLL,X
        LDA     #>120
        STA     ICBLH,X
        LDA     #C_PUTREC
        STA     ICCOM,X
        JMP     CIOV

; ---------------------------------------------------------------------------
        .segment "RODATA"

; DOS 2.5's code at SECADR: select the XE bank, then compute the sector's
; address as $4000 + (N mod 128)*128 into $32/$33.  $43 = (N mod 128)*2.
secold: JSR     $12CB                   ; bank select (SEI, PORTB)
        LDA     $43
        SEC
        ROR     A                       ; $80 + (N mod 128)
        LSR     A                       ; $40 + (N mod 128)/2, C = N bit 0
        STA     $33
        LDA     #$00
        ROR     A
        STA     $32

; Replacement for an XL: no bank select, base RDBASE instead of $40.
; 2*RDBASE + (N mod 128) is a 9-bit sum; ROR brings the carry back in.
secnew: LDA     $43
        LSR     A                       ; N mod 128, C = 0
        ADC     #<(RDBASE*2)
        ROR     A                       ; RDBASE + (N mod 128)/2, C = N bit 0
        STA     $33
        LDA     #$00
        ROR     A
        STA     $32
        NOP
        NOP

; DOS 2.5's reset code at DOSRST, and its replacement: call the hook, which
; does these two instructions itself
rstold: LDA     #$00
        STA     $159E
rstnew: JSR     HOOK
        NOP
        NOP

; Reset hook, copied to HOOK.  On SYSTEM RESET the OS sets RAMTOP back to
; the top of RAM and opens the screen there, then calls DOS's reset code.
hookimg:
        .org    HOOK
        LDA     #$00                    ; the two instructions we replaced
        STA     $159E
protect:
        LDA     #RDBASE                 ; reserve RDBASE-$9F for the disk
        STA     RAMTOP
        STA     RAMSIZ
        LDX     #IOCB0                  ; reopen E: so the screen moves down
        LDA     #C_CLOSE
        STA     ICCOM
        JSR     CIOV
        LDX     #IOCB0
        LDA     #C_OPEN
        STA     ICCOM
        LDA     #<hename
        STA     ICBAL
        LDA     #>hename
        STA     ICBAH
        LDA     #12                     ; read/write: the screen editor
        STA     ICAX1
        LDA     #0
        STA     ICAX2
        JMP     CIOV                    ; sets MEMTOP below the new screen
hename: .byte   "E:", EOL
hookend:
        .reloc
HOOKLEN = hookend - HOOK
        .assert HOOKLEN <= 64, error, "reset hook must fit in sector 0's slot"

; VTOC bitmap for sectors 0-127 (bit 7 = lowest sector, 1 = free)
vtocmap:
        .byte   $0F                     ;   0-7:   4-7 free
        .res    12, $FF                 ;   8-103: free
        .byte   $00                     ; 104-111: VTOC/directory
        .byte   $7F                     ; 112-119: 113-119 free
        .byte   $FF                     ; 120-127: free

d8name:  .byte  "D8:", EOL
srcname: .byte  "D1:DUP.SYS", EOL
dstname: .byte  "D8:DUP.SYS", EOL
xlmsg:   .byte  "D8: RAM DISK READY (115 SECTORS)", EOL
xemsg:   .byte  "D8: 130XE RAM DISK READY", EOL
dosmsg:  .byte  "RAMDISK: NOT DOS 2.5, D8: NOT SET UP", EOL
errmsg:  .byte  "RAMDISK ERROR "
errnum:  .byte  "000", EOL      ; patched at run time (in RAM, file-loaded)

; ---------------------------------------------------------------------------
; Not stored in the file; follows the code in memory
        .segment "BSS"

isxe:    .res   1               ; $FF: extended RAM (130XE), 0: stock XL
pbsave:  .res   1               ; PORTB during xetest
mainsave:.res   1               ; main RAM byte at XETEST
banksave:.res   1               ; XE bank 0 byte at XETEST
rdstat:  .res   1               ; status of the last read
buffer:  .res   BUFSIZE         ; copy buffer, kept below the RAM disk
