; CPC SPEECH - text to speech for the Amstrad CPC: a background ROM with the RSX commands
;   |SAY,"text"        say English text (the NRL letter-to-sound rules, then the allophones)
;   |SAYP,"HH EH L OW" say phonemes (ARPAbet names, spaces between; , and . are pauses)
;   |VOICE,n           0: 4-bit sound (one AY channel), 1: near 8-bit (three channels, the default)
; The allophones are in the data ROMs in the slots after this one (tools/mkspeech.js).
; BASIC 1.0 (the 464) takes no string in a command: a$="text":|SAY,@a$ (works on all). The 464
; starts ROMs 1-7 only: this one in 1-3 (AMSDOS is 7), its data ROMs in the three slots after it.
; (c) 2026 Cyborg Unicorn Pty Ltd
;
; Playing: the Z80 writes the AY's volume itself, one sample every 128 microseconds (7812.5 Hz,
; two scan lines), interrupts off, in an exactly timed loop run from RAM (the data ROMs are
; paged in at &C000 over this one). |SAY returns when it has finished speaking.
;
; Memory: the ROM takes &8C0 bytes at the top of memory when it starts (IY points at them on a
; command): page P (the first page boundary in them) holds
;   P+&000 channel C's volumes        P+&100 channel A's         P+&200 channel B's
;   P+&300 the text, made ready (then the 4-bit volumes, while 4-bit sound plays)
;   P+&400 the sounds to play         P+&500 the sounds' index
;   P+&600 the player (copied there)  P+&780 the variables (IY on a command)

            device  NOSLOT64K
            org     #C000

RESERVE     equ     #8C0

; the firmware
TXT_OUTPUT  equ     #BB5A
KL_CURR_SEL equ     #B912

; the variables, IY+
V_P         equ     0               ; page P (its high byte)
V_OWN       equ     1               ; this ROM's slot
V_MODE      equ     2               ; 0 4-bit, 1 8-bit
V_PH        equ     3               ; (2) the next sound to play
V_DIR       equ     5               ; rule matching: 1 forwards, 255 backwards
V_RULE      equ     6               ; (2) the rule being tried
V_LP        equ     8               ; (2) its LEFT
V_LN        equ     10
V_MP        equ     11              ; (2) its MATCH
V_MN        equ     13
V_RP        equ     14              ; (2) its RIGHT
V_RN        equ     16
V_PP        equ     17              ; (2) its phonemes
V_PN        equ     19
V_NEXT      equ     20              ; (2) the rule after it
V_POS       equ     22              ; (2) the place in the text
V_OUT       equ     24              ; (2) where the next sound goes
V_MAGIC     equ     26              ; (2) set once the variables are set up

; ---- the ROM's header ----
            db      1               ; a background ROM
            db      1, 0, 0         ; mark 1, version 0.0
            dw      names
            jp      init
            jp      cmd_say
            jp      cmd_sayp
            jp      cmd_voice
names:      db      "CPC SPEEC", "H" + #80
            db      "SA", "Y" + #80
            db      "SAY", "P" + #80
            db      "VOIC", "E" + #80
            db      0

; ---- init: DE the lowest free byte, HL the highest: &8C0 bytes taken from the top ----
init:
            push    de
            ld      de, RESERVE
            or      a
            sbc     hl, de
            push    hl
            ; the variables: P from the area (the firmware gives it to commands in IY)
            inc     hl
            call    page_p
            ld      d, a
            ld      e, 0
            ld      hl, #0780
            add     hl, de
            ld      (hl), a         ; V_P
            inc     hl
            inc     hl
            ld      (hl), 1         ; V_MODE: 8-bit
            ld      de, V_MAGIC - V_MODE
            add     hl, de
            ld      (hl), #5A
            inc     hl
            ld      (hl), #C8
            ld      hl, signon
            call    print
            pop     hl
            push    hl
            inc     hl
            call    page_p
            call    check_roms
            pop     hl
            pop     de
            scf
            ret
signon:     db      " CPC Speech 1.0", 13, 10, 0

; check_roms: A = P. Each data ROM looked at in the slot after this one: "SPDATAn" at &C008,
; or a message saying where it should be. (A routine in P+&600, as the player will be, pages
; each one in and reads it: this ROM can't page itself out.)
check_roms:
            ld      d, a
            add     a, 6
            ld      h, a            ; HL = P+&600: the routine
            ld      l, 0
            push    hl
            ex      de, hl          ; DE = P+&600
            ld      hl, rchk
            ld      bc, rchk_end - rchk
            ldir
            call    KL_CURR_SEL
            ld      c, a            ; C: this ROM
            ld      b, 1            ; B: the data ROM's number
cr_loop:
            pop     hl
            push    hl
            push    bc
            ld      a, c
            add     a, b
            ld      c, a            ; its slot
            ld      a, h
            inc     a
            ld      d, a
            ld      e, 0            ; DE = P+&700: what it read
            push    de
            call    KL_CURR_SEL     ; A: this ROM, put back after
            call    call_hl
            pop     hl              ; what it read against "SPDATAn"
            pop     bc
            push    bc
            ld      de, spdata
            ld      b, 6
cr_cmp:
            ld      a, (de)
            cp      (hl)
            jr      nz, cr_bad
            inc     de
            inc     hl
            djnz    cr_cmp
            pop     bc
            push    bc
            ld      a, b
            add     a, "0"
            cp      (hl)
            jr      z, cr_ok
cr_bad:
            pop     bc
            push    bc
            ld      hl, msg_rom1
            call    print
            ld      a, b
            add     a, "0"
            call    TXT_OUTPUT
            ld      hl, msg_rom2
            call    print
            ld      a, c
            add     a, b
            call    print_dec
            ld      hl, msg_rom3
            call    print
cr_ok:
            pop     bc
            inc     b
            ld      a, b
            cp      DATAROMS + 1
            jr      c, cr_loop
            pop     hl
            ld      a, 10           ; a blank line after the sign-on
            call    TXT_OUTPUT
            ld      a, 13
            jp      TXT_OUTPUT
call_hl:
            jp      (hl)
spdata:     db      "SPDATA"
msg_rom1:   db      " ** SPDATA", 0
msg_rom2:   db      ".ROM is not in ROM ", 0
msg_rom3:   db      13, 10, 0
; print_dec: A in decimal
print_dec:
            ld      c, 100
            call    pd_digit
            ld      c, 10
            call    pd_digit
            add     a, "0"
            jp      TXT_OUTPUT
pd_digit:
            ld      b, "0" - 1
pd_1:
            inc     b
            sub     c
            jr      nc, pd_1
            add     a, c
            push    af
            ld      a, b
            call    TXT_OUTPUT
            pop     af
            ret
; copied to P+&600: C the ROM to read, A this one, DE where to: 8 bytes from its &C008
rchk:
            ld      b, #DF
            out     (c), c
            ld      hl, #C008
            ld      bc, 8
            ldir
            ld      b, #DF
            ld      c, a
            out     (c), c
            ret
rchk_end:

; page_p: HL the area's start -> A the high byte of the first page boundary in it
page_p:
            ld      a, l
            or      a
            ld      a, h
            ret     z
            inc     a
            ret

print:
            ld      a, (hl)
            or      a
            ret     z
            call    TXT_OUTPUT
            inc     hl
            jr      print

; setup: IY (the area) -> IY the variables, P set up: the tables, the index, the player copied
setup:
            push    iy
            pop     hl
            call    page_p
            ld      h, a
            ld      l, 0
            push    hl
            ld      de, #0780
            add     hl, de
            push    hl
            pop     iy
            pop     de              ; DE = P
            ld      (iy+V_P), d
            call    KL_CURR_SEL
            ld      (iy+V_OWN), a
            ld      hl, tab_c       ; the three tables: P (C), P+&100 (A), P+&200 (B)
            ld      bc, 768
            ldir
            ld      a, (iy+V_P)     ; the player: P+&600
            add     a, 6
            ld      d, a
            ld      e, 0
            ld      hl, player
            ld      bc, player_end - player
            ldir
            ld      a, (iy+V_P)     ; the index: P+&500, each sound's slot, address
            add     a, 5
            ld      d, a
            ld      e, 0
            ld      hl, snd_index
            ld      b, SOUNDS
setup_i:
            ld      a, (hl)
            add     a, (iy+V_OWN)
            inc     a               ; the data ROMs: the slots after this one
            ld      (de), a
            inc     hl
            inc     de
            ldi
            ldi
            inc     bc
            inc     bc
            djnz    setup_i
            ret

; ---- |VOICE,n ----
cmd_voice:
            cp      1
            jr      nz, voice_bad
            push    iy
            call    setup
            ld      a, (ix+0)
            or      a
            jr      z, voice_0
            ld      a, 1
voice_0:
            ld      (iy+V_MODE), a
            pop     iy
            ret
voice_bad:
            ld      hl, msg_voice
            jp      print
msg_voice:  db      "Use |VOICE,0 (4-bit) or |VOICE,1 (8-bit)", 13, 10, 0

; ---- |SAY,"text" ----
cmd_say:
            cp      1
            jr      nz, say_bad
            push    iy
            call    setup
            call    get_text
            call    translate
            call    speak
            pop     iy
            ret
say_bad:
            ld      hl, msg_say
            jp      print
msg_say:    db      "Use |SAY,", 34, "text", 34, 13, 10, 0

; ---- |SAYP,"phonemes" ----
cmd_sayp:
            cp      1
            jr      nz, sayp_bad
            push    iy
            call    setup
            call    get_text
            call    phonemes
            call    speak
            pop     iy
            ret
sayp_bad:
            ld      hl, msg_sayp
            jp      print
msg_sayp:   db      "Use |SAYP,", 34, "HH EH L OW", 34, 13, 10, 0

; ---- out_*: the sounds to play, in P+&400 (at most 250, then 255) ----
out_start:
            ld      a, (iy+V_P)
            add     a, 4
            ld      (iy+V_OUT+1), a
            ld      (iy+V_OUT), 0
            ld      a, PH_UP
            ; fall into out_sound
; out_sound: sound A
out_sound:
            push    hl
            ld      l, (iy+V_OUT)
            ld      h, (iy+V_OUT+1)
            ld      b, a
            ld      a, l
            cp      250
            jr      nc, os_full
            ld      (hl), b
            inc     (iy+V_OUT)
os_full:
            pop     hl
            ret
; out_code: a code the rules give: a phoneme, or a pause (some gaps)
out_code:
            cp      PH_WORD
            jr      c, out_sound
            ld      b, 1
            jr      z, oc_gaps
            ld      b, 6
            cp      PH_COMMA
            jr      z, oc_gaps
            ld      b, 12
oc_gaps:
            push    bc
            ld      a, PH_GAP
            call    out_sound
            pop     bc
            djnz    oc_gaps
            ret
out_end:
            ld      a, PH_DOWN
            call    out_sound
            ld      l, (iy+V_OUT)
            ld      h, (iy+V_OUT+1)
            ld      (hl), 255
            ret

            include "core.asm"

; ---- speak: the sounds in P+&400 played (the player in RAM) ----
speak:
            ld      a, (iy+V_MODE)  ; 4-bit: its table over the text (done with now), P+&300
            or      a
            jr      nz, sk_8
            ld      a, (iy+V_P)
            add     a, 3
            ld      d, a
            ld      e, 0
            ld      hl, tab_4
            ld      bc, 256
            ldir
sk_8:
            ld      a, (iy+V_P)
            add     a, 4
            ld      (iy+V_PH+1), a
            ld      (iy+V_PH), 0
            ld      a, (iy+V_P)
            add     a, 6
            ld      h, a
            ld      l, 0
            jp      (hl)            ; the player returns to speak's caller

; ---- the player: copied to P+&600 and run there (relative jumps only). IY: the variables ----
player:
            di
            ld      b, #F4          ; AY register 7 = &3F: tones and noise off (port A input)
            ld      a, 7
            out     (c), a
            ld      b, #F6
            ld      a, #C0
            out     (c), a
            xor     a
            out     (c), a
            ld      b, #F4
            ld      a, #3F
            out     (c), a
            ld      b, #F6
            ld      a, #80
            out     (c), a
            xor     a
            out     (c), a
            jr      pl_next
; 4-bit: channel B only (selected again for each sound), 128 microseconds too
pl_4:
            ld      a, (iy+V_P)     ; the 4-bit table: P+&300
            add     a, 3
            ld      h, a
            ld      b, #F4
            ld      a, 9
            out     (c), a
            ld      b, #F6
            out     (c), c
            out     (c), e
pl_4l:
            ld      a, (ix+0)       ; 5
            cp      255             ; 2
            jr      z, pl_next      ; 2
            inc     ix              ; 3
            ld      l, a            ; 1
            ld      a, (hl)         ; 2
            ld      b, #F4          ; 2
            out     (c), a          ; 4
            ld      b, #F6          ; 2
            out     (c), d          ; 4
            out     (c), e          ; 4: 31
            nop                     ; 1
            ld      a, 23           ; 4 * 23 + 1 = 93
pl_4d:
            dec     a
            jr      nz, pl_4d
            jr      pl_4l           ; 3: 128
; the next sound: its data ROM paged in, IX its first byte
pl_next:
            ld      l, (iy+V_PH)
            ld      h, (iy+V_PH+1)
            ld      a, (hl)
            inc     (iy+V_PH)
            cp      255
            jr      z, pl_done
            ld      l, a            ; its index entry: P+&500 + 3 * the sound
            add     a, a
            add     a, l
            ld      l, a
            ld      a, (iy+V_P)
            add     a, 5
            ld      h, a
            ld      c, (hl)         ; the data ROM
            inc     hl
            ld      e, (hl)
            inc     hl
            ld      d, (hl)
            ld      b, #DF
            out     (c), c          ; paged in at &C000
            push    de
            pop     ix
            ld      c, #C0          ; the constants: select, write, inactive
            ld      d, #80
            ld      e, 0
            ld      a, (iy+V_MODE)
            or      a
            jr      z, pl_4
            ld      a, (iy+V_P)
            inc     a
            ld      h, a            ; channel A's table (B's the page after, C's the page before)
            jr      pl_8
; one sample in exactly 128 microseconds (two scan lines): B, A and C written (a step on the
; ladder: see tools/mkspeech.js)
pl_8:
            ld      a, (ix+0)       ; 5
            cp      255             ; 2
            jr      z, pl_next      ; 2
            inc     ix              ; 3
            ld      l, a            ; 1
            inc     h               ; 1: B (P+&200) first
            ld      b, #F4          ; register 9 (B)
            ld      a, 9
            out     (c), a
            ld      b, #F6
            out     (c), c
            out     (c), e
            ld      b, #F4
            ld      a, (hl)
            out     (c), a
            ld      b, #F6
            out     (c), d
            out     (c), e          ; 36
            dec     h               ; 1: then A (P+&100)
            ld      b, #F4          ; register 8 (A)
            ld      a, 8
            out     (c), a
            ld      b, #F6
            out     (c), c
            out     (c), e
            ld      b, #F4
            ld      a, (hl)
            out     (c), a
            ld      b, #F6
            out     (c), d
            out     (c), e          ; 36
            dec     h               ; 1: then C (P+&000)
            ld      b, #F4          ; register 10 (C)
            ld      a, 10
            out     (c), a
            ld      b, #F6
            out     (c), c
            out     (c), e
            ld      b, #F4
            ld      a, (hl)
            out     (c), a
            ld      b, #F6
            out     (c), d
            out     (c), e          ; 36
            inc     h               ; 1: back to A's
            jr      pl_8            ; 3: 128
pl_done:
            ld      c, (iy+V_OWN)   ; this ROM back
            ld      b, #DF
            out     (c), c
            ld      d, 8            ; the volumes 0
pl_d1:
            ld      b, #F4
            out     (c), d
            ld      b, #F6
            ld      a, #C0
            out     (c), a
            xor     a
            out     (c), a
            ld      b, #F4
            out     (c), a
            ld      b, #F6
            ld      a, #80
            out     (c), a
            xor     a
            out     (c), a
            inc     d
            ld      a, d
            cp      11
            jr      nz, pl_d1
            ei
            ret
player_end:
            assert  player_end - player <= #180   ; it must fit below the variables

            include "../build/gen/tables.inc"
            include "../build/gen/index.inc"
            include "../build/gen/rules.inc"

            ds      #10000 - $, #FF
