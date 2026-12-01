; Test harness (emulator only). Appended to AUTORUN.SYS as an INIT segment:
; runs the RAM disk setup, then gathers results into RESULT ($3A00..) and
; writes it to D1:RESULT.BIN, then loops forever.
;
; RESULT layout:
;   +0  entry counter for this harness (detects AUTORUN re-entry)
;   +1  DRVBYT after setup
;   +2  byte at $153F after setup
;   +3  len lo/hi, sum lo/hi of D1:DUP.SYS     (+3..+6)
;   +7  len lo/hi, sum lo/hi of D8:DUP.SYS     (+7..+10)
;   +11 last CIO status
;   +12 byte at $4000 (RAM-disk "sector 0") after DOS-entry replay
;   +16 D8: directory listing text (EOL-separated)

CIOV  = $E456
ICCOM = $0342
ICBAL = $0344
ICBAH = $0345
ICBLL = $0348
ICBLH = $0349
ICAX1 = $034A
ICAX2 = $034B
START = $3000
RESULT= $3A00
DIRBUF= RESULT+16
PTR   = $CB
COUNT = $06FF

        .segment "EXEHDR"
        .word   $FFFF
        .segment "MAINHDR"
        .word   __MAIN_START__
        .word   __BSS_LOAD__ - 1
        .segment "RUNHDR"
        .word   $02E2
        .word   $02E3
        .segment "RUNAD"
        .word   test
        .import __MAIN_START__, __BSS_LOAD__

        .segment "CODE"
test:
        inc     COUNT
        lda     COUNT
        sta     RESULT
        jsr     START

        ; Replay what DOS does on entry: open D8:MEM.SAV (update) on IOCB #2,
        ; which fails, then close IOCB #2 anyway.  Must not touch D8:.
        ldx     #$20
        lda     #<memsav
        sta     ICBAL,x
        lda     #>memsav
        sta     ICBAH,x
        lda     #12
        sta     ICAX1,x
        lda     #0
        sta     ICAX2,x
        lda     #3
        sta     ICCOM,x
        jsr     CIOV
        ldx     #$20
        lda     #$0C
        sta     ICCOM,x
        jsr     CIOV
        lda     $4000
        sta     RESULT+12
        lda     $070A
        sta     RESULT+1
        lda     $153F
        sta     RESULT+2

        lda     #<d1dup
        ldy     #>d1dup
        jsr     sumfile
        ldx     #3
        jsr     store
        lda     #<d8dup
        ldy     #>d8dup
        jsr     sumfile
        ldx     #7
        jsr     store

        ; directory of D8: into DIRBUF
        ldx     #$30
        lda     #$0C
        sta     ICCOM,x
        jsr     CIOV
        ldx     #$30
        lda     #<d8dir
        sta     ICBAL,x
        lda     #>d8dir
        sta     ICBAH,x
        lda     #6
        sta     ICAX1,x
        lda     #0
        sta     ICAX2,x
        lda     #3
        sta     ICCOM,x
        jsr     CIOV
        lda     #<DIRBUF
        sta     PTR
        lda     #>DIRBUF
        sta     PTR+1
@line:  ldx     #$30
        lda     #5              ; get record
        sta     ICCOM,x
        lda     PTR
        sta     ICBAL,x
        lda     PTR+1
        sta     ICBAH,x
        lda     #40
        sta     ICBLL,x
        lda     #0
        sta     ICBLH,x
        jsr     CIOV
        sty     RESULT+11
        bmi     @done
        clc
        lda     PTR
        adc     ICBLL+$30
        sta     PTR
        bcc     @line
        inc     PTR+1
        bne     @line
@done:  ldx     #$30
        lda     #$0C
        sta     ICCOM,x
        jsr     CIOV
        ; write RESULT..RESULT+$1FF to D1:RESULT.BIN, then hang
        ldx     #$30
        lda     #<resname
        sta     ICBAL,x
        lda     #>resname
        sta     ICBAH,x
        lda     #8
        sta     ICAX1,x
        lda     #0
        sta     ICAX2,x
        lda     #3
        sta     ICCOM,x
        jsr     CIOV
        ldx     #$30
        lda     #11
        sta     ICCOM,x
        lda     #<RESULT
        sta     ICBAL,x
        lda     #>RESULT
        sta     ICBAH,x
        lda     #0
        sta     ICBLL,x
        lda     #2
        sta     ICBLH,x
        jsr     CIOV
        ldx     #$30
        lda     #$0C
        sta     ICCOM,x
        jsr     CIOV
hang:   jmp     hang

store:  lda     len
        sta     RESULT,x
        lda     len+1
        sta     RESULT+1,x
        lda     sum
        sta     RESULT+2,x
        lda     sum+1
        sta     RESULT+3,x
        rts

; sumfile: A/Y = name. Reads file byte by byte via IOCB #3; len/sum.
sumfile:
        sta     PTR
        sty     PTR+1
        lda     #0
        sta     len
        sta     len+1
        sta     sum
        sta     sum+1
        ldx     #$30
        lda     #$0C
        sta     ICCOM,x
        jsr     CIOV
        ldx     #$30
        lda     PTR
        sta     ICBAL,x
        lda     PTR+1
        sta     ICBAH,x
        lda     #4
        sta     ICAX1,x
        lda     #0
        sta     ICAX2,x
        lda     #3
        sta     ICCOM,x
        jsr     CIOV
        bmi     @close
@rd:    ldx     #$30
        lda     #7
        sta     ICCOM,x
        lda     #0
        sta     ICBLL,x
        sta     ICBLH,x
        jsr     CIOV            ; length 0 => single byte in A
        bmi     @close
        clc
        adc     sum
        sta     sum
        bcc     :+
        inc     sum+1
:       inc     len
        bne     @rd
        inc     len+1
        bne     @rd
@close: ldx     #$30
        lda     #$0C
        sta     ICCOM,x
        jmp     CIOV

        .segment "RODATA"
d1dup:  .byte   "D1:DUP.SYS", $9B
d8dup:  .byte   "D8:DUP.SYS", $9B
d8dir:  .byte   "D8:*.*", $9B
resname:.byte   "D1:RESULT.BIN", $9B
memsav: .byte   "D8:MEM.SAV", $9B
        .segment "BSS"
len:    .res    2
sum:    .res    2
