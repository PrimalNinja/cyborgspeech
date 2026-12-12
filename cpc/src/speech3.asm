; CPC SPEECH 3 - text to speech for the Amstrad CPC 6128, the voice made as it speaks (no
; recordings): a background ROM with the RSX commands
;   |CY,"text"         say English text (any words: the NRL letter-to-sound rules)
;   |CYP,"HH EH L OW"  say phonemes (ARPAbet names, spaces between; , . ? are pauses)
;   |PITCH,n           the voice's pitch in Hz, 62-250 (0: the usual, 108)
; At start-up it says how much extra memory there is behind port &7F (tested without changing
; it: up to 512K), " xKB Speech Memory".
; Its data ROM (build/SAYDATA.ROM, 16K: the voice's tables) goes in the slot after this one.
; (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
;
; It takes no memory for good: nothing at start-up, and nothing kept between commands but the
; pitch (4 bytes at the end of bank &C7). For each |CY / |CYP, with interrupts off:
;   - main memory &8000-&8DFF is kept in bank &C4 (&4000-&4DFF); from then on it runs on its own
;     stack in there (the caller's may be anywhere, &4000-&7FFF and &8000-&8DFF too)
;   - the text is copied to &8600 (from where it was, or from the kept copy if it was in there)
;   - the rules make the codes; the part that runs in RAM (src/v3cpc.asm) is copied to &8700
;   - it makes the voice into the rest of the other 64K (&C4 from &4E00, &C5, &C6, &C7) and plays
;     it, part by part
;   - main memory &8000-&8DFF is put back, RAM left at &C0, then interrupts on again
; The firmware's interrupt routine keeps the gate array's setting in BC' and a flag in F's carry
; (the other register set): BC' is kept on the caller's stack on the way in and put back, and
; that carry cleared, before interrupts go on again.
; The other 64K's contents are not kept (the 6128's second 64K: &C4-&C7).

            device  NOSLOT64K
            org     #C000

TXT_OUTPUT  equ     #BB5A
KL_CURR_SEL equ     #B912
WORK        equ     #8000           ; main memory used while speaking (page P)
WSIZE       equ     #E00
VARS        equ     WORK + #D80
STACK       equ     WORK + WSIZE    ; our own stack: down from &8E00 to the variables
BLOCK       equ     WORK + #700     ; the RAM part
TEXTIN      equ     WORK + #600     ; the text as given (the echo's page, until it is needed)
KEEP        equ     #4000           ; where WORK is kept, in bank &C4
PITCHAT     equ     #7FFC           ; the pitch, in bank &C7: &5A, &C8, the beat, the span

            include "v3vars.inc"   ; the variables, V_*

; ---- the ROM's header ----
            db      1               ; a background ROM
            db      3, 0, 0         ; mark 3, version 0.0
            dw      names
            jp      init
            jp      cmd_say
            jp      cmd_sayp
            jp      cmd_pitch
names:      db      "CPC SPEECH ", "3" + #80
            db      "C", "Y" + #80
            db      "CY", "P" + #80
            db      "PITC", "H" + #80
            db      0

; ---- init: the sign-on and the extra memory there is; no memory taken (DE, HL back as they came)
init:
            push    hl
            push    de
            ld      hl, signon
            call    print
            pop     de
            pop     hl
            push    hl
            push    de
            call    memtest         ; A: the 16K banks there are behind &7F (0-32)
            ld      l, a            ; x 16: the KB
            ld      h, 0
            add     hl, hl
            add     hl, hl
            add     hl, hl
            add     hl, hl
            ld      a, " "
            call    TXT_OUTPUT
            call    print_num
            ld      hl, msg_kb
            call    print
            pop     de
            pop     hl
            scf
            ret
signon:     db      " Cyborg Speech 3.0 (c) Cyborg Unicorn", 13, 10, 0
msg_kb:     db      "KB Speech Memory", 13, 10, 0

; memtest: HL the highest free byte (33 bytes under it hold the bytes tested, for now) -> A the
; 16K banks of extra memory behind port &7F: each of the 32 settings &C4-&C7, &CC-&CF ... &FC-&FF
; (512K) and main memory: its byte at &4000 kept, each given its own mark, each counted that still
; has its own (a setting that only shows another bank, or main memory, has lost its mark to the
; last one written), then every byte put back, the last kept first (so a byte seen twice gets its
; first, true value). Interrupts off meanwhile; RAM left at &C0.
memtest:
            ld      de, -40
            add     hl, de
            push    hl
            di
            ld      e, 0            ; keep: each bank's byte, then main memory's
mt_keep:
            call    mt_sel
            ld      a, (#4000)
            ld      (hl), a
            inc     hl
            inc     e
            bit     5, e
            jr      z, mt_keep
            ld      bc, #7FC0
            out     (c), c
            ld      a, (#4000)
            ld      (hl), a
            ld      e, 0            ; mark: each bank with its number + &40, main memory &3F
mt_mark:
            call    mt_sel
            ld      a, e
            add     a, #40
            ld      (#4000), a
            inc     e
            bit     5, e
            jr      z, mt_mark
            ld      bc, #7FC0
            out     (c), c
            ld      a, #3F
            ld      (#4000), a
            ld      c, 0            ; count: those with their own mark
            ld      e, 0
mt_count:
            call    mt_sel
            ld      a, e
            add     a, #40
            ld      d, a
            ld      a, (#4000)
            cp      d
            jr      nz, mt_c1
            inc     c
mt_c1:
            inc     e
            bit     5, e
            jr      z, mt_count
            pop     hl              ; put back: main memory first, then banks 31 to 0
            push    bc
            ld      bc, #7FC0
            out     (c), c
            ld      de, 32
            add     hl, de
            ld      a, (hl)
            ld      (#4000), a
            ld      e, 31
mt_back:
            dec     hl
            call    mt_sel
            ld      a, (hl)
            ld      (#4000), a
            dec     e
            bit     7, e
            jr      z, mt_back
            ld      bc, #7FC0
            out     (c), c
            ei
            pop     bc
            ld      a, c
            ret
; mt_sel: the setting for bank E (0-31): &C4 + (E and 3) + (E and &1C) x 2
mt_sel:
            ld      a, e
            and     #1C
            add     a, a
            ld      d, a
            ld      a, e
            and     3
            add     a, d
            add     a, #C4
            ld      b, #7F
            out     (c), a
            ret

print:
            ld      a, (hl)
            or      a
            ret     z
            call    TXT_OUTPUT
            inc     hl
            jr      print

; ---- |CY,"text" / |CYP,"phonemes" ----
cmd_say:
            cp      1
            jp      nz, say_bad
            xor     a
            jr      say_go
cmd_sayp:
            cp      1
            jp      nz, sayp_bad
            ld      a, 1
say_go:
            push    iy
            ex      af, af'         ; A': the mode
            call    KL_CURR_SEL     ; A: this ROM's slot
            di
            exx                     ; <--- NEW: the firmware's BC' kept on the caller's stack. Its interrupt
            push    bc              ; <--- NEW  routine sends C' to the gate array to page the lower ROM in, and
            exx                     ; <--- NEW  everything from here on uses the other set (BC' ends up as &7FC0)
            DIAGB   DG_RED          ; (diagnostic: started)
            ld      l, (ix + 0)     ; the descriptor (before anything moves): B the length,
            ld      h, (ix + 1)     ; DE the text, C the slot
            ld      b, (hl)
            inc     hl
            ld      e, (hl)
            inc     hl
            ld      d, (hl)
            ld      c, a
            exx                     ; (kept in the other set)
            ld      ix, 0           ; IX: the caller's stack (it may be anywhere: none of it is
            add     ix, sp          ; used from here until it is back)
            ld      bc, #7FC4       ; main memory's WORK kept in bank &C4
            out     (c), c
            ld      hl, WORK
            ld      de, KEEP
            ld      bc, WSIZE
            ldir
            ld      bc, #7FC0
            out     (c), c
            ld      sp, STACK       ; our own stack, in WORK
            push    ix              ; (the caller's, kept on it)
            DIAGB   DG_YELLOW       ; (diagnostic: memory kept, on our stack)
            exx
            ld      h, d            ; HL: the text
            ld      l, e
            ld      e, c            ; E: the slot
            ld      iy, VARS
            ld      (iy + V_P), WORK / 256
            ld      (iy + V_OWN), e
            inc     e
            ld      (iy + V_DROM), e
            ld      (iy + V_DESC), b
            ld      (iy + V_DESC + 1), low TEXTIN
            ld      (iy + V_DESC + 2), high TEXTIN
            ld      (iy + V_PARM), low (VARS + V_DESC)
            ld      (iy + V_PARM + 1), high (VARS + V_DESC)
            ld      de, TEXTIN      ; the text to TEXTIN, each byte from where it is now
            ld      a, b
            or      a
            jr      z, sg_texted
sg_char:
            ld      a, h
            cp      high WORK
            jr      c, sg_main
            cp      high (WORK + WSIZE)
            jr      nc, sg_main
            push    bc              ; in WORK: from its kept copy (&80-&8D -> &40-&4D)
            ld      bc, #7FC4
            out     (c), c
            res     7, h
            set     6, h
            ld      a, (hl)
            res     6, h
            set     7, h
            ld      c, #C0
            out     (c), c
            pop     bc
            jr      sg_got
sg_main:
            ld      a, (hl)
sg_got:
            ld      (de), a
            inc     hl
            inc     de
            djnz    sg_char
sg_texted:
            ld      ix, VARS + V_PARM
            ex      af, af'         ; the text to codes (the mode)
            or      a
            jr      nz, sg_ph
            call    v3_text
            jr      sg_coded
sg_ph:
            call    v3_phon
sg_coded:
            ld      hl, ram_part    ; the RAM part to &8700
            ld      de, BLOCK
            ld      bc, ram_end - ram_part
            ldir
            ld      bc, #7FC7       ; the pitch, if one was set
            out     (c), c
            ld      hl, PITCHAT
            ld      a, (hl)
            cp      #5A
            jr      nz, sg_pd
            inc     hl
            ld      a, (hl)
            cp      #C8
            jr      nz, sg_pd
            inc     hl
            ld      a, (hl)
            ld      (BLOCK + 3), a
            inc     hl
            ld      a, (hl)
            ld      (BLOCK + 4), a
sg_pd:
            ld      c, #C0
            out     (c), c
            DIAGB   DG_GREEN        ; (diagnostic: the codes made)
            call    BLOCK           ; speak. A: 0 said, 1 no data ROM
            ex      af, af'         ; (A': the result)
            pop     iy              ; the caller's stack
            ld      bc, #7FC4       ; main memory's WORK back (our stack with it)
            out     (c), c
            ld      hl, KEEP
            ld      de, WORK
            ld      bc, WSIZE
            ldir
            ld      bc, #7FC0
            out     (c), c
            ld      sp, iy
            DIAGB   DG_MAGENTA      ; (diagnostic: memory back, the caller's stack)
            exx                     ; <--- NEW: the firmware's BC' back, before interrupts go on again
            pop     bc              ; <--- NEW
            exx                     ; <--- NEW
            or      a               ; <--- NEW: and the carry in F' clear, as the firmware's interrupt routine needs it
            ex      af, af'
            ei
            pop     iy
            DIAGB   DG_WHITE        ; (diagnostic: returning)
            or      a
            ret     z
            ld      hl, msg_data1   ; no data ROM
            call    print
            call    KL_CURR_SEL
            inc     a
            call    print_dec
            ld      hl, msg_data2
            jp      print
say_bad:
            ld      hl, msg_say
            jp      print
sayp_bad:
            ld      hl, msg_sayp
            jp      print
msg_say:    db      "Use |CY,", 34, "text", 34, 13, 10, 0
msg_sayp:   db      "Use |CYP,", 34, "HH EH L OW", 34, 13, 10, 0
msg_data1:  db      "SAYDATA.ROM is not in ROM ", 0
msg_data2:  db      " (the slot after CPC SPEECH 3)", 13, 10, 0

; ---- |PITCH,n: kept in bank &C7's last 4 bytes ----
cmd_pitch:
            cp      1
            jr      nz, pitch_bad
            ld      e, (ix + 0)
            ld      d, (ix + 1)
            ld      a, d
            or      e
            ld      bc, 0           ; 0: the usual (the marker cleared)
            jr      z, pitch_set
            call    v3_pitch
            jr      nc, pitch_bad
            ld      c, a
            ld      a, #5A
pitch_set:
            di
            push    bc
            ld      bc, #7FC7
            out     (c), c
            pop     bc
            ld      hl, PITCHAT
            ld      (hl), a
            inc     hl
            ld      (hl), #C8
            inc     hl
            ld      (hl), c
            inc     hl
            ld      (hl), b
            ld      bc, #7FC0
            out     (c), c
            ei
            ret
pitch_bad:
            ld      hl, msg_pitch
            jp      print
msg_pitch:  db      "Use |PITCH,n (62 to 250 Hz; 0 the usual)", 13, 10, 0

; print_num: HL in decimal, no leading noughts
print_num:
            ld      b, 0            ; (B: a digit printed yet)
            ld      de, 10000
            call    pn_digit
            ld      de, 1000
            call    pn_digit
            ld      de, 100
            call    pn_digit
            ld      de, 10
            call    pn_digit
            ld      a, l
            add     a, "0"
            jp      TXT_OUTPUT
pn_digit:
            ld      a, "0" - 1
pn_1:
            inc     a
            or      a
            sbc     hl, de
            jr      nc, pn_1
            add     hl, de
            cp      "0"
            jr      nz, pn_2
            inc     b
            dec     b
            ret     z               ; a leading nought: not printed
pn_2:
            ld      b, 1
            push    hl
            push    bc
            call    TXT_OUTPUT
            pop     bc
            pop     hl
            ret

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

            include "v3front.asm"
            include "../build/gen/rules.inc"

; the RAM part (src/v3cpc.asm, assembled for &8700)
ram_part:
            ifdef   C4ONLY
            incbin  "../build/gen/v3cpc_c4.bin"
            else
            ifdef   DIAG
            incbin  "../build/gen/v3cpc_diag.bin"
            else
            incbin  "../build/gen/v3cpc.bin"
            endif
            endif
ram_end:
            assert  ram_end - ram_part <= VARS - BLOCK
rom_end:
            assert  rom_end <= #10000
            ds      #10000 - $
            ifdef   C4ONLY
            savebin "../build/test/SPEECH3_C4ONLY.ROM", #C000, #4000
            else
            ifdef   DIAG
            savebin "../build/test/SPEECH3_DIAG.ROM", #C000, #4000
            else
            savebin "../build/SPEECH3.ROM", #C000, #4000
            endif
            endif
