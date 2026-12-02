; ---------------------------------------------------------------------------
; XLRAMDISK - AUTORUN.SYS that enables the DOS 2.5 RAM disk (D8:) on a
; stock 64K Atari 800XL.
;
; Automates the tip by Larry Nocella, A.N.A.L.O.G. Computing #35 (Oct 1985):
;   POKE 1802,PEEK(1802)+128 / load RAMDISK.COM / format D8: /
;   write DOS to D8: / delete D8:DOS.SYS / POKE 5439,56
;
; On an XL, RAMDISK.COM's 130XE memory test fails and the only thing it
; does is JSR $07E0 (DOS re-init), which activates D8: because bit 7 of
; DRVBYT is already set.  So this program does that directly, then formats
; D8:, copies D1:DUP.SYS to D8:, and points DOS at D8:DUP.SYS.
;
; NOTE: without real XE banks the RAM disk lives in main RAM $4000-$7FFF,
; so only about 101 sectors are usable (DOS still reports 499 free).
; ---------------------------------------------------------------------------

; --- DOS 2.5 locations ------------------------------------------------------
DRVBYT  = $070A         ; 1802: drive bitmap, bit 7 = drive 8
DOSINIT = $07E0         ; DOS re-initialisation (allocates drive buffers)
DUPDRV  = $153F         ; 5439: drive digit of "D1:DUP.SYS" inside DOS.SYS

; --- OS / CIO --------------------------------------------------------------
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

        ; 1. POKE 1802,PEEK(1802)+128 and re-init DOS (what RAMDISK.COM does)
        ORA     #$80                    ; A still holds DRVBYT: add drive 8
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
        ; write state from our copy, writing "sector 0" ($4000) and the
        ; directory entry (DUP.SYS shows 085 sectors).  A read open/close
        ; on IOCB #2 makes that later close harmless.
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

        ; Tell the user, then return to DOS
        LDA     #<okmsg
        LDY     #>okmsg
        JSR     print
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

d8name:  .byte  "D8:", EOL
srcname: .byte  "D1:DUP.SYS", EOL
dstname: .byte  "D8:DUP.SYS", EOL
okmsg:   .byte  "D8: RAM DISK READY (ABOUT 101 SECTORS)", EOL
errmsg:  .byte  "RAMDISK ERROR "
errnum:  .byte  "000", EOL      ; patched at run time (in RAM, file-loaded)

; ---------------------------------------------------------------------------
; Not stored in the file; follows the code in memory ($31B3-$35B3)
        .segment "BSS"

rdstat:  .res   1               ; status of the last read
buffer:  .res   BUFSIZE         ; copy buffer, kept below $4000 (the RAM disk)
