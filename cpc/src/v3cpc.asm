; v3cpc.asm - CPC SPEECH v3 on the 6128: the part that runs in RAM, at &8700 (the ROM,
; src/speech3.asm, copies it there for each command).
; (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
;
; It takes no memory for good. For each command, with interrupts off, the ROM keeps main memory's
; &8000-&8DFF in bank &C4 (&4000-&4DFF), uses it, and puts it back before interrupts go on again.
; The voice goes into the rest of the 6128's other 64K: bank &C4 from &4E00, then &C5, &C6, &C7
; (up to about 7.9 seconds a part), and is played from there by the Z80 (three AY channels, the
; ladder: tables at P, P+1, P+2), one sample every 128 microseconds exactly (two scan lines);
; then the next part, if there is one (a part ends at a pause when it can, after 7.4 seconds).
; The data ROM (the slot after this one: "S3DT") is paged in at &C000 meanwhile; RAM is left
; at &C0, this ROM paged back.
;
; Page P (&80): P+0 channel C's volumes, P+1 A's, P+2 B's (a sample byte -> volume), P+3 the
; text, P+4-P+5 the codes, P+6 the echo, P+7 this, P+&D80 the variables (IY).

            device  NOSLOT64K
            include "v3vars.inc"
PB          equ     #80             ; page P: main memory &8000-&8DFF, kept in bank &C4 meanwhile
VC_BUF      equ     #4E00           ; the voice: bank &C4 from here (after the kept &E00), &C5-&C7
            ifdef   C4ONLY
VC_LAST     equ     0               ; (the test build: bank &C4 only, parts of up to 1.6 seconds)
            else
VC_LAST     equ     3               ; the last bank: &C7
            endif
V3D         equ     #C0
V3RING      equ     PB + 6
            include "../build/gen/v3tab.inc"

; a sample into the other 64K: HL' the place, &4000-&7FFF of bank (v3c_bank)
            macro   V3_OUT
            exx
            ld      (hl), a
            inc     hl
            bit     7, h
            call    nz, v3c_next
            exx
            endm

            org     PB * 256 + #700
v3c_base:
            jp      v3c_speak       ; +0: IY the variables (V_OWN, V_DROM). A back: 0 said, 1 no data ROM
v3c_p0:     db      72              ; +3, +4: the pitch (the ROM sets them)
v3c_span:   db      9

; ---- v3c_speak: A the data ROM's slot, C this ROM's. A back: 0 said, 1 no data ROM ----
v3c_speak:
            di
            ld      a, (iy + V_OWN)
            ld      (vc_own + 1), a
            ld      b, #DF          ; the data ROM in
            ld      a, (iy + V_DROM)
            out     (c), a
            ld      hl, #C000 + V3_SIG  ; is it the data ROM? ("S3DT" after its name)
            ld      a, (hl)
            cp      "S"
            jp      nz, vc_nodata
            inc     hl
            ld      a, (hl)
            cp      "3"
            jp      nz, vc_nodata
            inc     hl
            ld      a, (hl)
            cp      "D"
            jp      nz, vc_nodata
            ld      c, 0            ; the ladder's three tables: a sample byte -> each volume
vc_tab:
            ld      h, V3D + V3_LADDER
            ld      l, c
            ld      e, (hl)         ; its step
            ld      d, V3D + V3_STEPS
            ld      h, PB + 1       ; A at P+1
            ld      a, (de)
            ld      (hl), a
            ld      a, e
            add     a, 64
            ld      e, a
            ld      a, (de)
            inc     h               ; B at P+2
            ld      (hl), a
            ld      a, e
            add     a, 64
            ld      e, a
            ld      a, (de)
            ld      h, PB           ; C at P
            ld      (hl), a
            inc     c
            jr      nz, vc_tab
            ld      a, (v3c_p0)
            ld      (v3_p0), a
            ld      a, (v3c_span)
            ld      (v3_span), a
            ld      hl, (PB + 4) * 256
            call    v3_start
            ld      a, 7            ; the AY: tones and noise off
            ld      c, #3F
            call    vc_ay
vc_part:
            DIAGB   DG_BLUE         ; (diagnostic: making the voice)
            ld      bc, #7FC4       ; the voice into the other 64K, from bank &C4's &4000
            out     (c), c
            ld      a, 0
            ld      (vc_bank), a
            exx
            ld      hl, VC_BUF
            exx
            xor     a
            ld      (vc_last), a
vc_frame:
            call    v3_frame
            jr      c, vc_done      ; all made
            ld      a, (vc_bank)    ; in the last bank: past &7800, stop at a pause; past &7F00, stop
            cp      VC_LAST
            jr      nz, vc_frame
            exx
            ld      a, h
            exx
            cp      #7F
            jr      nc, vc_play
            cp      #78
            jr      c, vc_frame
            ld      a, (v3_sfl)
            and     V3F_KEEP
            jr      z, vc_frame
            jr      vc_play
vc_done:
            ld      a, 1
            ld      (vc_last), a
vc_play:
            exx                     ; silence to the end of the page
vc_pad:
            ld      a, l
            or      a
            jr      z, vc_padded
            ld      (hl), 0
            inc     hl
            jr      vc_pad
vc_padded:
            ld      a, h            ; where it ends: the bank and page (none: nothing to play;
            exx                     ; padded to &8000: the next bank's &4000)
            ld      c, a
            ld      a, (vc_bank)
            bit     7, c
            jr      z, vc_endset
            inc     a
            ld      c, #40
vc_endset:
            ld      (vc_endb + 1), a
            ld      a, c
            ld      (vc_endh + 1), a
            call    v3c_play
            ld      a, (vc_last)
            or      a
            jr      z, vc_part
            ld      bc, #7FC0       ; main RAM back
            out     (c), c
            ld      d, 8            ; the volumes 0
vc_quiet:
            ld      a, d
            ld      c, 0
            call    vc_ay
            inc     d
            ld      a, d
            cp      11
            jr      nz, vc_quiet
            xor     a
vc_back:
            push    af
vc_own:
            ld      c, 0            ; this ROM back
            ld      b, #DF
            out     (c), c
            pop     af
            ret                     ; (interrupts still off: the ROM puts main memory back first)
vc_nodata:
            ld      a, 1
            jr      vc_back

; vc_ay: AY register A = C
vc_ay:
            ld      b, #F4
            out     (c), a
            ld      b, #F6
            ld      a, #C0
            out     (c), a
            xor     a
            out     (c), a
            ld      b, #F4
            out     (c), c
            ld      b, #F6
            ld      a, #80
            out     (c), a
            xor     a
            out     (c), a
            ret

; v3c_next: (from V3_OUT, the other set) HL at &8000: the next bank, HL &4000
v3c_next:
            push    af
            ld      a, (vc_bank)
            inc     a
            ld      (vc_bank), a
            add     a, #C4
            ld      bc, #7F00
            ld      c, a
            out     (c), c
            ld      h, #40
            pop     af
            ret

; ---- v3c_play: from bank &C4's &4000 to the end, one sample every 128 microseconds ----
v3c_play:
            DIAGB   DG_CYAN         ; (diagnostic: playing)
            ld      bc, #7FC4
            out     (c), c
            ld      ix, VC_BUF
            ld      a, 0
            ld      (vc_pb), a
            ld      c, #C0          ; the constants: select, write, inactive
            ld      d, #80
            ld      e, 0
            ld      h, PB + 1       ; A's table (B's the page after, C's the page before)
            jr      vp_end          ; (nothing at all to play: ends at once)
vp_loop:
            ld      l, (ix + 0)     ; 5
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
            nop                     ; 6
            nop
            nop
            nop
            nop
            nop
            inc     ixl             ; 2
            jp      nz, vp_loop     ; 3: 128
            inc     ixh             ; the next page; past &7FFF the next bank
            ld      a, ixh
            cp      #80
            jr      nz, vp_end
            ld      ixh, #40
            ld      a, (vc_pb)
            inc     a
            ld      (vc_pb), a
            cp      VC_LAST + 1
            jr      nc, vp_end      ; (past the last bank: the end, as vc_padded set it)
            add     a, #C4
            ld      b, #7F
            out     (c), a
vp_end:
            ld      a, (vc_pb)      ; at the end?
vc_endb:
            cp      0
            jp      nz, vp_loop
            ld      a, ixh
vc_endh:
            cp      0
            jp      nz, vp_loop
            ret

vc_bank:    db      0               ; making: the bank (0-3)
vc_pb:      db      0               ; playing: the bank
vc_last:    db      0               ; the last part

            include "v3core.asm"
v3c_end:
            assert  v3c_end <= PB * 256 + #D80
            ifdef   C4ONLY
            savebin "../build/gen/v3cpc_c4.bin", v3c_base, v3c_end - v3c_base
            else
            ifdef   DIAG
            savebin "../build/gen/v3cpc_diag.bin", v3c_base, v3c_end - v3c_base
            else
            savebin "../build/gen/v3cpc.bin", v3c_base, v3c_end - v3c_base
            endif
            endif
