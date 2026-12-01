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
CIOV    = $E456
ICCOM   = $0342
ICSTA   = $0343
ICBAL   = $0344
ICBAH   = $0345
ICBLL   = $0348
ICBLH   = $0349
ICAX1   = $034A
ICAX2   = $034B

C_OPEN  = $03
C_GETCH = $07
C_PUTCH = $0B
C_CLOSE = $0C
C_PUTREC= $09
C_FORMAT= $FE

IOCB0   = $00
IOCB1   = $10
IOCB2   = $20

EOL     = $9B
EOFERR  = $88

BUFSIZE = 1024

        .segment "EXEHDR"
        .word   $FFFF

        .segment "MAINHDR"
        .word   __MAIN_START__
        .word   __BSS_LOAD__ - 1

        .segment "RUNHDR"
        .word   $02E0
        .word   $02E1

        .segment "RUNAD"
        .word   start

        .import __MAIN_START__, __BSS_LOAD__

; ---------------------------------------------------------------------------
        .segment "CODE"

start:
        ; Already set up (DOS re-entered us, or warm restart)? Do nothing.
        lda     DRVBYT
        bpl     setup
        rts
setup:

        ; 1. POKE 1802,PEEK(1802)+128 and re-init DOS (what RAMDISK.COM does)
        ora     #$80
        sta     DRVBYT
        jsr     DOSINIT

        ; 2. Format D8:  (XIO 254,#1,0,0,"D8:")
        ldx     #IOCB1
        jsr     close
        jmp     format
err1:   jmp     error           ; trampoline for out-of-range branches
format: ldx     #IOCB1
        lda     #C_FORMAT
        sta     ICCOM,x
        lda     #<d8name
        sta     ICBAL,x
        lda     #>d8name
        sta     ICBAH,x
        lda     #0
        sta     ICAX1,x
        sta     ICAX2,x
        jsr     CIOV
        bmi     err1

        ; 3. Copy D1:DUP.SYS -> D8:DUP.SYS
        ldx     #IOCB1
        lda     #<srcname
        ldy     #>srcname
        jsr     setname
        lda     #4              ; read
        sta     ICAX1,x
        jsr     open
        bmi     err1

        ldx     #IOCB2
        jsr     close
        ldx     #IOCB2
        lda     #<dstname
        ldy     #>dstname
        jsr     setname
        lda     #8              ; write
        sta     ICAX1,x
        jsr     open
        bmi     err1

copyloop:
        ldx     #IOCB1
        lda     #C_GETCH
        jsr     setbuf
        jsr     CIOV
        sty     rdstat
        bpl     @write
        cpy     #EOFERR
        bne     error
@write:
        ; write however many bytes were actually read
        lda     ICBLL+IOCB1
        ora     ICBLH+IOCB1
        beq     @eof
        ldx     #IOCB2
        lda     ICBLL+IOCB1
        sta     ICBLL,x
        lda     ICBLH+IOCB1
        sta     ICBLH,x
        lda     #C_PUTCH
        sta     ICCOM,x
        lda     #<buffer
        sta     ICBAL,x
        lda     #>buffer
        sta     ICBAH,x
        jsr     CIOV
        bmi     error
@eof:
        lda     rdstat
        bpl     copyloop

        ldx     #IOCB2
        jsr     close
        bmi     error
        ldx     #IOCB1
        jsr     close

        ; Leave IOCB #2's FMS file state "read", not "write".  When DOS is
        ; entered it tries to open D8:MEM.SAV on IOCB #2 and then closes it
        ; even though the open failed; DOS 2.5's FMS then acts on the stale
        ; write state from our copy, writing "sector 0" ($4000) and the
        ; directory entry (DUP.SYS shows 085 sectors).  A read open/close
        ; on IOCB #2 makes that later close harmless.
        ldx     #IOCB2
        lda     #<dstname
        ldy     #>dstname
        jsr     setname
        lda     #4              ; read
        sta     ICAX1,x
        jsr     open
        ldx     #IOCB2
        jsr     close

        ; 4. POKE 5439,56 - DOS now loads DUP.SYS (and MEM.SAV) from D8:
        lda     #'8'
        sta     DUPDRV

        lda     #<okmsg
        ldy     #>okmsg
        jsr     print
done:
        rts

; --- error: print "RAMDISK ERROR nnn" (Y = CIO status) ---------------------
error:
        tya
        pha
        ldx     #IOCB1
        jsr     close
        ldx     #IOCB2
        jsr     close
        pla
        ldx     #0
@h:     cmp     #100
        bcc     @t
        sbc     #100
        inx
        bne     @h
@t:     pha
        txa
        ora     #'0'
        sta     errnum
        pla
        ldx     #0
@tl:    cmp     #10
        bcc     @u
        sbc     #10
        inx
        bne     @tl
@u:     ora     #'0'
        sta     errnum+2
        txa
        ora     #'0'
        sta     errnum+1
        lda     #<errmsg
        ldy     #>errmsg
        jmp     print

; --- helpers ----------------------------------------------------------------
; setname: X = IOCB, A/Y = filename address
setname:
        sta     ICBAL,x
        tya
        sta     ICBAH,x
        lda     #0
        sta     ICAX2,x
        rts

open:
        lda     #C_OPEN
        sta     ICCOM,x
        jmp     CIOV

close:
        lda     #C_CLOSE
        sta     ICCOM,x
        jmp     CIOV

; setbuf: X = IOCB, A = command; point at buffer with BUFSIZE length
setbuf:
        sta     ICCOM,x
        lda     #<buffer
        sta     ICBAL,x
        lda     #>buffer
        sta     ICBAH,x
        lda     #<BUFSIZE
        sta     ICBLL,x
        lda     #>BUFSIZE
        sta     ICBLH,x
        rts

; print: A/Y = EOL-terminated message, written to E: via IOCB #0
print:
        ldx     #IOCB0
        sta     ICBAL,x
        tya
        sta     ICBAH,x
        lda     #<120
        sta     ICBLL,x
        lda     #>120
        sta     ICBLH,x
        lda     #C_PUTREC
        sta     ICCOM,x
        jmp     CIOV

; ---------------------------------------------------------------------------
        .segment "RODATA"

d8name:  .byte  "D8:", EOL
srcname: .byte  "D1:DUP.SYS", EOL
dstname: .byte  "D8:DUP.SYS", EOL
okmsg:   .byte  "D8: RAM DISK READY (ABOUT 101 SECTORS)", EOL
errmsg:  .byte  "RAMDISK ERROR "
errnum:  .byte  "000", EOL      ; patched at run time (in RAM, file-loaded)

; ---------------------------------------------------------------------------
        .segment "BSS"

rdstat:  .res   1
buffer:  .res   BUFSIZE
