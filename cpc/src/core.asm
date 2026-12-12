; core.asm - CPC SPEECH's shared part (the ROM, speech.asm, and the Plus's, speechp.asm):
; the text made ready, the NRL rules, |SAYP's phoneme names. It writes its codes with out_start,
; out_code and out_end, which each includes itself. IY: the variables, P their page (V_P)
; (c) 2026 Cyborg Unicorn Pty Ltd

; get_text: the string (IX: its descriptor's address) made ready in P+&300: capitals, digits as
; words, a space round every run of other characters, spaces squeezed to one, a space at each
; end, 0 before and after. At most 250 characters
get_text:
            ld      l, (ix+0)
            ld      h, (ix+1)
            ld      c, (hl)         ; the length
            inc     hl
            ld      e, (hl)
            inc     hl
            ld      d, (hl)         ; DE: the characters
            ld      a, (iy+V_P)
            add     a, 3
            ld      h, a
            ld      l, 0
            ld      (hl), 0         ; the guard before
            inc     l
            ld      (hl), " "
            inc     l
gt_loop:
            ld      a, c
            or      a
            jr      z, gt_end
            dec     c
            ld      a, (de)
            inc     de
            cp      "a"
            jr      c, gt_1
            cp      "z" + 1
            jr      nc, gt_1
            and     #DF             ; a small letter: a capital
gt_1:
            cp      9
            jr      z, gt_sp
            cp      13
            jr      z, gt_sp
            cp      10
            jr      z, gt_sp
            cp      " "
            jr      z, gt_sp
            cp      "A"
            jr      c, gt_other
            cp      "Z" + 1
            jr      c, gt_put
gt_other:
            cp      128
            jr      nc, gt_loop     ; (not ASCII: dropped)
            push    af
            ld      a, " "
            call    gt_add
            pop     af
            cp      "0"
            jr      c, gt_o1
            cp      "9" + 1
            jr      nc, gt_o1
            ; a digit: its word
            push    de
            sub     "0"
            ld      de, digits
            or      a
            jr      z, gt_d2
            ld      b, a
gt_d1:
            ld      a, (de)
            inc     de
            or      a
            jr      nz, gt_d1
            djnz    gt_d1
gt_d2:
            ld      a, (de)
            or      a
            jr      z, gt_d3
            call    gt_add
            inc     de
            jr      gt_d2
gt_d3:
            pop     de
            jr      gt_sp
gt_o1:
            call    gt_add
gt_sp:
            ld      a, " "
gt_put:
            call    gt_add
            jr      gt_loop
gt_end:
            ld      a, " "
            call    gt_add
            ld      (hl), 0         ; the guard after
            ret
; gt_add: A into the text (a space after a space is not added; full at 250)
gt_add:
            cp      " "
            jr      nz, gt_a1
            dec     l
            ld      a, (hl)
            inc     l
            cp      " "
            ret     z
            ld      a, " "
gt_a1:
            ld      b, a
            ld      a, l
            cp      251
            ret     nc
            ld      (hl), b
            inc     l
            ret
digits:     db      "ZERO", 0, "ONE", 0, "TWO", 0, "THREE", 0, "FOUR", 0
            db      "FIVE", 0, "SIX", 0, "SEVEN", 0, "EIGHT", 0, "NINE", 0

; ---- translate: the text (P+&300) to sounds with the rules ----
translate:
            call    out_start
            ld      a, (iy+V_P)
            add     a, 3
            ld      h, a
            ld      l, 2            ; after the space at the start
tr_loop:
            ld      a, (hl)
            or      a
            jp      z, out_end      ; the guard: done
            ld      (iy+V_POS), l
            ld      (iy+V_POS+1), h
            ; its rules: A-Z, or the rest
            sub     "A"
            jr      c, tr_rest
            cp      26
            jr      c, tr_grp
tr_rest:
            ld      a, 26
tr_grp:
            add     a, a
            ld      e, a
            ld      d, 0
            ld      hl, rules_groups
            add     hl, de
            ld      e, (hl)
            inc     hl
            ld      d, (hl)
            ex      de, hl          ; HL: the group's first rule
tr_rule:
            ld      a, (hl)
            cp      255
            jp      z, tr_none
            ; its parts
            ld      (iy+V_LN), a
            inc     hl
            ld      (iy+V_LP), l
            ld      (iy+V_LP+1), h
            call    skip_a
            ld      a, (hl)
            ld      (iy+V_MN), a
            inc     hl
            ld      (iy+V_MP), l
            ld      (iy+V_MP+1), h
            call    skip_a
            ld      a, (hl)
            ld      (iy+V_RN), a
            inc     hl
            ld      (iy+V_RP), l
            ld      (iy+V_RP+1), h
            call    skip_a
            ld      a, (hl)
            ld      (iy+V_PN), a
            inc     hl
            ld      (iy+V_PP), l
            ld      (iy+V_PP+1), h
            call    skip_a
            ld      (iy+V_NEXT), l
            ld      (iy+V_NEXT+1), h
            ; MATCH at the place?
            ld      e, (iy+V_MP)
            ld      d, (iy+V_MP+1)
            ld      l, (iy+V_POS)
            ld      h, (iy+V_POS+1)
            ld      b, (iy+V_MN)
tr_m:
            ld      a, (de)
            cp      (hl)
            jr      nz, tr_no
            inc     de
            inc     hl
            djnz    tr_m
            ; RIGHT, from the place after MATCH, forwards
            ld      e, (iy+V_RP)
            ld      d, (iy+V_RP+1)
            ld      b, (iy+V_RN)
            ld      c, 1
            call    ctx
            jr      nc, tr_no
            ; LEFT, from the place before it, backwards
            ld      l, (iy+V_POS)
            ld      h, (iy+V_POS+1)
            dec     hl
            ld      e, (iy+V_LP)
            ld      d, (iy+V_LP+1)
            ld      b, (iy+V_LN)
            ld      c, 255
            call    ctx
            jr      nc, tr_no
            ; the rule: its phonemes, and on past MATCH
            ld      l, (iy+V_PP)
            ld      h, (iy+V_PP+1)
            ld      b, (iy+V_PN)
            ld      a, b
            or      a
            jr      z, tr_p2
tr_p1:
            ld      a, (hl)
            push    hl
            push    bc
            call    out_code
            pop     bc
            pop     hl
            inc     hl
            djnz    tr_p1
tr_p2:
            ld      l, (iy+V_POS)
            ld      h, (iy+V_POS+1)
            ld      a, l
            add     a, (iy+V_MN)
            ld      l, a
            jp      tr_loop
tr_no:
            ld      l, (iy+V_NEXT)
            ld      h, (iy+V_NEXT+1)
            jp      tr_rule
tr_none:
            ld      l, (iy+V_POS)   ; no rule: the character is skipped
            ld      h, (iy+V_POS+1)
            inc     l
            jp      tr_loop
skip_a:
            add     a, l            ; HL += A
            ld      l, a
            ret     nc
            inc     h
            ret

; ---- ctx: does the context (DE, B characters) match at HL, stepping by C (1, 255)?
; Carry set if it does. It tries every way # and : can match (backtracking, as the rules mean)
ctx:
            ld      a, b
            or      a
            scf
            ret     z
            ld      a, (de)
            cp      "#"
            jr      z, cx_hash
            cp      ":"
            jr      z, cx_colon
            cp      "^"
            jr      z, cx_cons
            cp      "."
            jr      z, cx_voiced
            cp      "+"
            jr      z, cx_front
            cp      "&"
            jp      z, cx_amp
            cp      "@"
            jp      z, cx_at
            cp      "%"
            jp      z, cx_pct
            cp      (hl)            ; anything else: itself
            jr      nz, cx_fail
cx_step:
            call    step
            inc     de
            dec     b
            jr      ctx
cx_fail:
            or      a
            ret
cx_cons:
            ld      a, (hl)
            call    is_cons
            jr      nc, cx_fail
            jr      cx_step
cx_voiced:
            ld      a, (hl)
            call    classes
            and     4
            jr      z, cx_fail
            jr      cx_step
cx_front:
            ld      a, (hl)
            call    classes
            and     8
            jr      z, cx_fail
            jr      cx_step
; # : one or more vowels, the most first
cx_hash:
            ld      a, (hl)
            call    is_vowel
            jr      nc, cx_fail
            ld      a, 1            ; the least it may take
            jr      cx_run
; : : any number of consonants, the most first, none last
cx_colon:
            xor     a
cx_run:
            push    af              ; the least
            ld      a, (de)
            ld      ixl, a          ; "#" or ":"
            push    de
            ld      e, 0            ; count the run, HL after it
cx_cnt:
            ld      a, ixl
            cp      "#"
            ld      a, (hl)
            jr      nz, cx_c1
            call    is_vowel
            jr      cx_c2
cx_c1:
            call    is_cons
cx_c2:
            jr      nc, cx_c3
            call    step
            inc     e
            jr      cx_cnt
cx_c3:
            ld      a, e
            pop     de
cx_try:                             ; A: how many it takes; on the stack: the least
            push    af
            push    hl
            push    de
            push    bc
            inc     de
            dec     b
            call    ctx
            pop     bc
            pop     de
            pop     hl
            jr      c, cx_ok
            pop     af
            ld      ixh, a          ; one fewer, unless that was the least
            pop     af
            push    af
            cp      ixh
            jr      z, cx_none
            ld      a, ixh
            dec     a
            call    unstep
            jr      cx_try
cx_ok:
            pop     af
            pop     af
            scf
            ret
cx_none:
            pop     af
            or      a
            ret

; & @ % : one of a list of strings (the rules' order), each tried in turn
cx_amp:
            ld      ix, amp_list
            jr      cx_alt
cx_at:
            ld      ix, at_list
            jr      cx_alt
cx_pct:
            bit     7, c            ; (only in RIGHT)
            jp      nz, cx_fail
            ld      ix, pct_list
cx_alt:
            ld      a, (ix+0)
            or      a
            jp      z, cx_fail
            push    hl
            call    has
            jr      nc, cx_an
            push    ix
            push    de
            push    bc
            inc     de
            dec     b
            call    ctx
            pop     bc
            pop     de
            pop     ix
            jr      c, cx_aok
cx_an:
            pop     hl
            ld      a, (ix+0)
            inc     a
            add     a, ixl
            ld      ixl, a
            jr      nc, cx_alt
            inc     ixh
            jr      cx_alt
cx_aok:
            pop     hl
            scf
            ret
; has: is the string at IX (length, characters) in the text at HL, going C's way (backwards: it
; ends at HL)? Carry set and HL past it if so, else HL kept
has:
            push    bc
            push    de
            push    hl
            ld      b, (ix+0)
            push    ix
            pop     de
            inc     de
            bit     7, c
            jr      nz, has_b
has_f:
            ld      a, (de)
            cp      (hl)
            jr      nz, has_no
            inc     de
            inc     hl
            djnz    has_f
            jr      has_yes
has_b:
            ld      a, b            ; from its last character backwards
            dec     a
            add     a, e
            ld      e, a
            jr      nc, has_b1
            inc     d
has_b1:
            ld      a, (de)
            cp      (hl)
            jr      nz, has_no
            dec     de
            dec     hl
            djnz    has_b1
has_yes:
            inc     sp
            inc     sp
            pop     de
            pop     bc
            scf
            ret
has_no:
            pop     hl
            pop     de
            pop     bc
            or      a
            ret
amp_list:   db      1, "S", 1, "C", 1, "G", 1, "Z", 1, "X", 1, "J", 2, "CH", 2, "SH", 0
at_list:    db      1, "T", 1, "S", 1, "R", 1, "D", 1, "L", 1, "Z", 1, "N", 1, "J"
            db      2, "TH", 2, "CH", 2, "SH", 0
pct_list:   db      2, "ER", 1, "E", 2, "ES", 2, "ED", 3, "ING", 3, "ELY", 0

step:
            bit     7, c
            jr      nz, step_b
            inc     hl
            ret
step_b:
            dec     hl
            ret
unstep:
            bit     7, c
            jr      nz, unstep_b
            dec     hl
            ret
unstep_b:
            inc     hl
            ret

; classes: A -> its classes (1 vowel, 2 consonant, 4 voiced consonant, 8 E I Y), 0 if no letter
classes:
            cp      "A"
            jr      c, cl_none
            cp      "Z" + 1
            jr      nc, cl_none
            push    hl
            sub     "A"
            ld      hl, class_tab
            add     a, l
            ld      l, a
            jr      nc, cl_1
            inc     h
cl_1:
            ld      a, (hl)
            pop     hl
            ret
cl_none:
            xor     a
            ret
is_vowel:
            call    classes
            and     1
            ret     z
            scf
            ret
is_cons:
            call    classes
            and     2
            ret     z
            scf
            ret
;                     A  B  C  D  E   F  G  H  I   J  K  L  M  N  O  P  Q  R  S  T  U  V  W  X  Y   Z
class_tab:  db        1, 6, 2, 6, 9,  2, 6, 2, 9,  6, 2, 6, 6, 6, 1, 2, 2, 6, 2, 2, 1, 6, 6, 2, 9,  6

; ---- phonemes: |SAYP's text (P+&300) to sounds: ARPAbet names between spaces; , and . pauses
phonemes:
            call    out_start
            ld      a, (iy+V_P)
            add     a, 3
            ld      h, a
            ld      l, 1
ph_loop:
            ld      a, (hl)
            or      a
            jp      z, out_end
            cp      " "
            jr      nz, ph_1
            inc     l
            jr      ph_loop
ph_1:
            cp      ","
            ld      b, PH_COMMA
            jr      z, ph_pause
            cp      "."
            ld      b, PH_STOP
            jr      z, ph_pause
            cp      "?"
            ld      b, PH_ASK
            jr      z, ph_pause
            ; a name: up to the next space; look it up
            push    hl
            ld      de, ph_names
            ld      c, 0            ; the code
ph_find:
            pop     hl
            push    hl
            ld      a, (de)
            or      a
            jr      z, ph_unknown
ph_cmp:
            ld      a, (de)
            or      a
            jr      z, ph_end_name
            cp      (hl)
            jr      nz, ph_skip
            inc     de
            inc     hl
            jr      ph_cmp
ph_end_name:
            ld      a, (hl)         ; the name must end here
            cp      " "
            jr      nz, ph_skip0
            ld      a, c
            push    hl
            call    out_code
            pop     hl
            inc     sp
            inc     sp
            jr      ph_loop
ph_skip0:
            inc     de
            inc     c
            jr      ph_find
ph_skip:
            ld      a, (de)
            inc     de
            or      a
            jr      nz, ph_skip
            inc     c
            jr      ph_find
ph_unknown:
            pop     hl              ; not a name: skipped to the next space
ph_u1:
            ld      a, (hl)
            or      a
            jr      z, ph_loop
            cp      " "
            jr      z, ph_loop
            inc     l
            jr      ph_u1
ph_pause:
            ld      a, b
            push    hl
            call    out_code
            pop     hl
            inc     l
            jr      ph_loop
ph_names:   db      "AA", 0, "AE", 0, "AH", 0, "AO", 0, "AW", 0, "AX", 0, "AY", 0, "EH", 0
            db      "ER", 0, "EY", 0, "IH", 0, "IY", 0, "OW", 0, "OY", 0, "UH", 0, "UW", 0
            db      "B", 0, "CH", 0, "D", 0, "DH", 0, "F", 0, "G", 0, "HH", 0, "JH", 0
            db      "K", 0, "L", 0, "M", 0, "N", 0, "NX", 0, "P", 0, "R", 0, "S", 0
            db      "SH", 0, "T", 0, "TH", 0, "V", 0, "W", 0, "WH", 0, "Y", 0, "Z", 0, "ZH", 0
            db      0

