; Test harness (emulator only). Appended to AUTORUN.SYS as an INIT segment:
; runs the RAM disk setup, then gathers results into RESULT ($3C00..) and
; writes it to D1:RESULT.BIN, then loops forever.
;
; RESULT layout:
;   +0  entry counter for this harness (detects AUTORUN re-entry)
;   +1  DRVBYT after setup
;   +2  byte at $153F after setup
;   +3  len lo/hi, sum lo/hi of D1:DUP.SYS     (+3..+6)
;   +7  len lo/hi, sum lo/hi of D8:DUP.SYS     (+7..+10)
;   +11 last CIO status
;   +12 byte at $6000 (XL RAM-disk "sector 0") after DOS-entry replay
;   +13 RAMTOP ($6A)
;   +14 byte at $5000 (marker $5A written before setup)
;   +15 byte at $4400 (marker $A5 written before setup; inside v1's disk)
;   +16 byte at $9480 (XL: first directory entry's flags, $42 = in use)
;   +17 MEMTOP hi ($02E6)
;   +18 status of writing 10000 bytes to D8:BIG.DAT (XL: 162 disk full)
;   +19 RAMTOP after a simulated SYSTEM RESET
;   +20 MEMTOP hi after the simulated reset
;   +21 byte at $6040 (XL reset hook) after GRAPHICS 8 and GRAPHICS 0
;   +32 D8: directory listing text (EOL-separated)

CIOV  = $E456           ; CIO entry: X = IOCB*16, status in Y
ICCOM = $0342
ICBAL = $0344
ICBAH = $0345
ICBLL = $0348
ICBLH = $0349
ICAX1 = $034A
ICAX2 = $034B
START = $3000           ; XLRAMDISK entry point
RESULT= $3C00           ; results area, written to D1:RESULT.BIN
DIRBUF= RESULT+32
PTR   = $CB             ; zero-page pointer (free for user programs)
COUNT = $06FF           ; entry counter, outside both programs

        .segment "EXEHDR"
        .word   $FFFF
        .segment "MAINHDR"
        .word   __MAIN_START__
        .word   __BSS_LOAD__ - 1
        .segment "RUNHDR"
        .word   $02E2                   ; INITAD: run as soon as this loads
        .word   $02E3
        .segment "RUNAD"
        .word   test
        .import __MAIN_START__, __BSS_LOAD__

        .segment "CODE"
test:
        ; Count entries, then run the RAM disk setup
        INC     COUNT
        LDA     COUNT
        STA     RESULT
        ; Markers in free RAM that the XL RAM disk must no longer touch
        LDA     #$5A
        STA     $5000
        LDA     #$A5
        STA     $4400
        JSR     START

        ; Replay what DOS does on entry: open D8:MEM.SAV (update) on IOCB #2,
        ; which fails, then close IOCB #2 anyway.  Must not touch D8:.
        LDX     #$20                    ; IOCB #2
        LDA     #<memsav
        STA     ICBAL,X
        LDA     #>memsav
        STA     ICBAH,X
        LDA     #12                     ; update (read/write)
        STA     ICAX1,X
        LDA     #0
        STA     ICAX2,X
        LDA     #3                      ; open
        STA     ICCOM,X
        JSR     CIOV                    ; fails: no MEM.SAV on D8:
        LDX     #$20
        LDA     #$0C                    ; close
        STA     ICCOM,X
        JSR     CIOV

        ; Record "sector 0" and the two DOS bytes the setup changes
        LDA     $6000                   ; XL: should still be 0
        STA     RESULT+12
        LDA     $070A                   ; DRVBYT
        STA     RESULT+1
        LDA     $153F                   ; drive digit of DUP.SYS name
        STA     RESULT+2
        ; Memory layout after setup
        LDA     $6A                     ; RAMTOP
        STA     RESULT+13
        LDA     $5000                   ; marker, should be intact
        STA     RESULT+14
        LDA     $4400                   ; marker, should be intact
        STA     RESULT+15
        LDA     $9480                   ; XL directory entry 0 flags
        STA     RESULT+16
        LDA     $02E6                   ; MEMTOP hi
        STA     RESULT+17

        ; Simulate SYSTEM RESET: the OS puts RAMTOP back to the top of RAM,
        ; opens the screen there, then calls DOS's reset code
        LDA     #$A0
        STA     $6A                     ; RAMTOP
        STA     $02E4                   ; RAMSIZ
        JSR     opene
        LDA     $08
        PHA
        LDA     #$FF                    ; WARMST: this is a warm start
        STA     $08
        JSR     $1540                   ; DOS's DOSINI routine
        PLA
        STA     $08
        LDA     $6A
        STA     RESULT+19
        LDA     $02E6
        STA     RESULT+20

        ; GRAPHICS 8 then GRAPHICS 0: screen clears must not reach the hook
        LDX     #$60                    ; IOCB #6, as BASIC uses
        LDA     #$0C                    ; close
        STA     ICCOM,X
        JSR     CIOV
        LDX     #$60
        LDA     #<sname
        STA     ICBAL,X
        LDA     #>sname
        STA     ICBAH,X
        LDA     #28                     ; 12 + 16: with text window
        STA     ICAX1,X
        LDA     #8                      ; mode 8
        STA     ICAX2,X
        LDA     #3                      ; open
        STA     ICCOM,X
        JSR     CIOV
        LDX     #$60
        LDA     #$0C                    ; close
        STA     ICCOM,X
        JSR     CIOV
        JSR     opene                   ; GRAPHICS 0
        LDA     $6040
        STA     RESULT+21

        ; Try to overfill D8: (10000 bytes of OS ROM) on IOCB #3
        LDX     #$30
        LDA     #<bigname
        STA     ICBAL,X
        LDA     #>bigname
        STA     ICBAH,X
        LDA     #8                      ; write
        STA     ICAX1,X
        LDA     #0
        STA     ICAX2,X
        LDA     #3                      ; open
        STA     ICCOM,X
        JSR     CIOV
        LDX     #$30
        LDA     #11                     ; put characters
        STA     ICCOM,X
        LDA     #<$C000
        STA     ICBAL,X
        LDA     #>$C000
        STA     ICBAH,X
        LDA     #<10000
        STA     ICBLL,X
        LDA     #>10000
        STA     ICBLH,X
        JSR     CIOV
        STY     RESULT+18               ; XL: 162 (disk full), XE: 1
        LDX     #$30
        LDA     #$0C                    ; close
        STA     ICCOM,X
        JSR     CIOV

        ; Length and checksum of both copies of DUP.SYS
        LDA     #<d1dup
        LDY     #>d1dup
        JSR     sumfile
        LDX     #3                      ; RESULT+3..+6
        JSR     store
        LDA     #<d8dup
        LDY     #>d8dup
        JSR     sumfile
        LDX     #7                      ; RESULT+7..+10
        JSR     store

        ; directory of D8: into DIRBUF
        LDX     #$30                    ; IOCB #3
        LDA     #$0C                    ; close first, in case it's open
        STA     ICCOM,X
        JSR     CIOV
        LDX     #$30
        LDA     #<d8dir
        STA     ICBAL,X
        LDA     #>d8dir
        STA     ICBAH,X
        LDA     #6                      ; directory read
        STA     ICAX1,X
        LDA     #0
        STA     ICAX2,X
        LDA     #3                      ; open
        STA     ICCOM,X
        JSR     CIOV
        LDA     #<DIRBUF                ; PTR = where the next line goes
        STA     PTR
        LDA     #>DIRBUF
        STA     PTR+1
        ; Read one listing line per pass until CIO reports an error (EOF)
@line:  LDX     #$30
        LDA     #5                      ; get record
        STA     ICCOM,X
        LDA     PTR
        STA     ICBAL,X
        LDA     PTR+1
        STA     ICBAH,X
        LDA     #40                     ; max line length
        STA     ICBLL,X
        LDA     #0
        STA     ICBLH,X
        JSR     CIOV
        STY     RESULT+11
        BMI     @done
        CLC                             ; PTR += bytes read (line + EOL)
        LDA     PTR
        ADC     ICBLL+$30
        STA     PTR
        BCC     @line
        INC     PTR+1
        BNE     @line                   ; always taken
@done:  LDX     #$30
        LDA     #$0C                    ; close
        STA     ICCOM,X
        JSR     CIOV

        ; write RESULT..RESULT+$1FF to D1:RESULT.BIN, then hang
        LDX     #$30
        LDA     #<resname
        STA     ICBAL,X
        LDA     #>resname
        STA     ICBAH,X
        LDA     #8                      ; write
        STA     ICAX1,X
        LDA     #0
        STA     ICAX2,X
        LDA     #3                      ; open
        STA     ICCOM,X
        JSR     CIOV
        LDX     #$30
        LDA     #11                     ; put characters
        STA     ICCOM,X
        LDA     #<RESULT
        STA     ICBAL,X
        LDA     #>RESULT
        STA     ICBAH,X
        LDA     #0                      ; length $0200
        STA     ICBLL,X
        LDA     #2
        STA     ICBLH,X
        JSR     CIOV
        LDX     #$30
        LDA     #$0C                    ; close
        STA     ICCOM,X
        JSR     CIOV
hang:   JMP     hang                    ; test runner's timeout stops atari800

; opene: close and reopen E: on IOCB #0 (what GRAPHICS 0 does)
opene:  LDX     #0
        LDA     #$0C                    ; close
        STA     ICCOM,X
        JSR     CIOV
        LDX     #0
        LDA     #<ename
        STA     ICBAL,X
        LDA     #>ename
        STA     ICBAH,X
        LDA     #12                     ; read/write
        STA     ICAX1,X
        LDA     #0
        STA     ICAX2,X
        LDA     #3                      ; open
        STA     ICCOM,X
        JMP     CIOV

; store: copy len and sum to RESULT+X..RESULT+X+3
store:  LDA     len
        STA     RESULT,X
        LDA     len+1
        STA     RESULT+1,X
        LDA     sum
        STA     RESULT+2,X
        LDA     sum+1
        STA     RESULT+3,X
        RTS

; sumfile: A/Y = name. Reads file byte by byte via IOCB #3; len/sum.
sumfile:
        STA     PTR                     ; keep the name; CIO changes Y
        STY     PTR+1
        LDA     #0
        STA     len
        STA     len+1
        STA     sum
        STA     sum+1
        ; Close IOCB #3, then open the file on it for reading
        LDX     #$30
        LDA     #$0C
        STA     ICCOM,X
        JSR     CIOV
        LDX     #$30
        LDA     PTR
        STA     ICBAL,X
        LDA     PTR+1
        STA     ICBAH,X
        LDA     #4                      ; read
        STA     ICAX1,X
        LDA     #0
        STA     ICAX2,X
        LDA     #3                      ; open
        STA     ICCOM,X
        JSR     CIOV
        BMI     @close
        ; Add each byte to sum and count it in len, until EOF
@rd:    LDX     #$30
        LDA     #7                      ; get characters
        STA     ICCOM,X
        LDA     #0
        STA     ICBLL,X
        STA     ICBLH,X
        JSR     CIOV                    ; length 0 => single byte in A
        BMI     @close                  ; EOF (or error)
        CLC
        ADC     sum                     ; sum += byte (16-bit)
        STA     sum
        BCC     :+
        INC     sum+1
:       INC     len                     ; len++ (16-bit)
        BNE     @rd
        INC     len+1
        BNE     @rd                     ; always taken
@close: LDX     #$30
        LDA     #$0C
        STA     ICCOM,X
        JMP     CIOV

        .segment "RODATA"
d1dup:  .byte   "D1:DUP.SYS", $9B
d8dup:  .byte   "D8:DUP.SYS", $9B
d8dir:  .byte   "D8:*.*", $9B
resname:.byte   "D1:RESULT.BIN", $9B
memsav: .byte   "D8:MEM.SAV", $9B
bigname:.byte   "D8:BIG.DAT", $9B
ename:  .byte   "E:", $9B
sname:  .byte   "S:", $9B
        .segment "BSS"
len:    .res    2
sum:    .res    2
