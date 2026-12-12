; v3front.asm - CPC SPEECH v3's text end: the text made ready and turned into phoneme codes
; with the NRL rules (core.asm, the same as the v1 ROMs'), the codes kept for src/v3core.asm.
; (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
;
; Included by each machine's program, with build/gen/rules.inc. IY: the variables (V_*), whose
; V_P is a page P of RAM: P+3 the text made ready (256 bytes), P+4 and P+5 the codes (up to 511,
; then 255).
;   v3_text   IX: a string's descriptor's address (as BASIC's: the length, then the address)
;             -> the codes at P+4 (get_text, translate)
;   v3_phon   the same for phoneme names (|SAYP: "HH EH L OW", , and . pauses)
;   then v3_start with HL = P+4 * 256 (v3core.asm)
;   v3_pitch  DE: Hz (62-250) -> A the beat at the start, B how much longer by the end (v3_p0,
;             v3_span), carry set; carry clear for any other Hz

            include "v3vars.inc"

v3_text:
            call    get_text
            jp      translate
v3_phon:
            call    get_text
            jp      phonemes

; ---- v3_pitch: the beat 7812.5 / Hz and 7812.5 / (0.89 Hz), each to the nearest sample (as
; tools/v3model.py) ----
v3_pitch:
            ld      a, d
            or      a
            ret     nz              ; (carry clear)
            ld      a, e
            cp      62
            ccf
            ret     nc
            cp      251
            ret     nc
            ld      hl, 15625       ; 2 x 7812.5: (15625 / Hz + 1) / 2
            call    vp_div
            ld      c, l
            ld      hl, 17556       ; 2 x 7812.5 / 0.89
            call    vp_div
            ld      a, l
            sub     c
            ld      b, a
            ld      a, c
            scf
            ret
vp_div:
            push    bc
            ld      b, 16
            xor     a
vp_d1:
            add     hl, hl
            rla
            jr      c, vp_d3        ; (past 255: more than E for certain)
            cp      e
            jr      c, vp_d2
vp_d3:
            sub     e
            inc     l
vp_d2:
            djnz    vp_d1
            inc     hl              ; to the nearest: (x + 1) / 2
            srl     h
            rr      l
            pop     bc
            ret

; ---- out_*: the codes, as they are, from P+4 (at most 511, then 255) ----
out_start:
            ld      a, (iy+V_P)
            add     a, 4
            ld      (iy+V_OUT+1), a
            ld      (iy+V_OUT), 0
            ret
out_code:
            push    hl
            ld      l, (iy+V_OUT)
            ld      h, (iy+V_OUT+1)
            ld      b, a
            ld      a, (iy+V_P)     ; full: the last place (P+5, 255) is for the end
            add     a, 5
            cp      h
            jr      nz, oc_room
            ld      a, l
            cp      255
            jr      z, oc_full
oc_room:
            ld      (hl), b
            inc     hl
            ld      (iy+V_OUT), l
            ld      (iy+V_OUT+1), h
oc_full:
            pop     hl
            ret
out_end:
            ld      l, (iy+V_OUT)
            ld      h, (iy+V_OUT+1)
            ld      (hl), 255
            ret

            include "core.asm"
