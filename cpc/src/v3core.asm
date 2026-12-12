; v3core.asm - CPC SPEECH v3: phoneme codes to samples, as tools/v3model.py makes them (exactly)
; (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
;
; Included by each machine's program (sjasmplus), which first defines:
;   V3D      the page (high byte) v3data.bin is at, while speaking (16K: build/gen/v3data.bin)
;   V3RING   a page of RAM for the echo (256 bytes, page aligned)
;   V3_OUT   a macro: give out the sample in A (signed, -128..127). It may use A, HL and the
;            other registers (exx), not BC, DE or IX
; and includes build/gen/v3tab.inc. The code must run in RAM (it changes itself).
;
;   v3_start   HL: the codes (tools/nrl.js's, 0-44, ended by 255). Counts the frames, sets up.
;   v3_frame   makes the next frame's 80 samples (each through V3_OUT). Carry set: there were
;              no more (nothing given out).
;
; A sample (v3_smp): three damped sines on the beat, the noise, the echo. Every 4 samples (v3_grp)
; the formants' levels are found again: the level at the beat less the E table's fall since it.
; Uses all the registers, IX and IY too (IY is kept).

PH_WORD_V3  equ     41
V3_NVOWEL   equ     16
V3F_NASAL   equ     1
V3F_NEXT    equ     2
V3F_KEEP    equ     4
V3F_LAST    equ     128

; ---- v3_start: HL the codes ----
v3_start:
            ld      (v3_cp), hl
            ; the frames there will be (as v3_nextseg finds them), less one: the pitch's fall
            ld      de, 0
            ld      a, 1
            ld      (v3_first), a
vs_code:
            ld      a, (hl)
            inc     hl
            cp      255
            jr      z, vs_counted
            push    hl
            call    v3_stress       ; C: stressed (1/0), HL: its first segment
vs_seg:
            ld      a, c            ; frames: stressed, or not
            or      a
            ld      a, (hl)
            jr      nz, vs_s
            inc     hl
            ld      a, (hl)
            dec     hl
vs_s:
            add     a, e
            ld      e, a
            jr      nc, vs_nc
            inc     d
vs_nc:
            inc     hl
            inc     hl
            ld      a, (hl)         ; flags
            push    de
            ld      de, V3_SEGLEN - 2
            add     hl, de
            pop     de
            and     V3F_LAST
            jr      z, vs_seg
            pop     hl
            jr      vs_code
vs_counted:
            ld      a, d
            or      e
            jr      z, vs_none
            dec     de
vs_none:
            ld      (v3_tot), de
            ld      a, 1
            ld      (v3_first), a
            ld      (v3_init), a
            ld      (v3_fi), a
            xor     a
            ld      (v3_sn), a
            ld      (v3_sfl), a     ; no segment yet: v3_nextseg takes the next code
            ld      (v3_e), a
            ld      (v3_lb1 + 1), a ; no beat yet: the levels 0, the count 1, t 0
            ld      (v3_lb2 + 1), a
            ld      (v3_lb3 + 1), a
            inc     a
            ld      (v3_bc), a
            ld      (v3_perl + 1), a
            xor     a
            ld      (v3_acc), a
            ld      (v3_acc + 1), a
            ld      hl, v3_c        ; the formants, levels and noise as they are: none
            ld      b, 8
vs_clr:
            ld      (hl), a
            inc     hl
            djnz    vs_clr
            ld      a, (v3_p0)
            ld      (v3_per), a
            ld      hl, V3RING * 256
vs_ring:
            ld      (hl), 0
            inc     l
            jr      nz, vs_ring
            ret

; ---- v3_stress: A a code. C: 1 if it is stressed (a word's first vowel), HL: its first segment
v3_stress:
            ld      c, 0
            cp      PH_WORD_V3
            jr      nz, vt_nw
            ld      b, a
            ld      a, 1
            ld      (v3_first), a
            ld      a, b
vt_nw:
            cp      V3_NVOWEL
            jr      nc, vt_seg
            ld      b, a
            ld      a, (v3_first)
            ld      c, a
            xor     a
            ld      (v3_first), a
            ld      a, b
vt_seg:
            add     a, a            ; its index entry
            add     a, V3_SEGIDX
            ld      l, a
            ld      h, V3D
            ld      a, (hl)
            inc     l
            ld      h, (hl)
            ld      l, a
            ld      a, h
            add     a, V3D
            ld      h, a
            ret

; ---- v3_nextseg: the next segment's targets. Carry: no more ----
v3_nextseg:
            ld      a, (v3_init)    ; none yet: the first code
            or      a
            jr      nz, vn_code
            ld      a, (v3_sfl)     ; the phoneme's last segment done: the next code
            and     V3F_LAST
            jr      nz, vn_code
            ld      hl, (v3_sp)     ; else its next segment
            ld      de, V3_SEGLEN
            add     hl, de
            jr      vn_seg
vn_code:
            ld      hl, (v3_cp)
            ld      a, (hl)
            cp      255
            scf
            ret     z
            inc     hl
            ld      (v3_cp), hl
            call    v3_stress
            ld      a, c
            ld      (v3_str), a
vn_seg:
            ld      (v3_sp), hl
            ld      a, (v3_str)
            or      a
            ld      a, (hl)         ; frames
            inc     hl
            jr      nz, vn_fs
            ld      a, (hl)
vn_fs:
            ld      (v3_sn), a
            inc     hl
            ld      a, (hl)         ; flags
            ld      (v3_sfl), a
            inc     hl
            ld      a, (v3_str)     ; the levels: stressed, or not
            or      a
            jr      nz, vn_ls
            inc     hl
            inc     hl
            inc     hl
vn_ls:
            ld      de, v3_t + 3    ; t_lv
            ldi
            ldi
            ldi
            ld      a, (v3_str)
            or      a
            jr      z, vn_lu
            inc     hl
            inc     hl
            inc     hl
vn_lu:
            ld      de, v3_t        ; t_inc: its own
            ldi
            ldi
            ldi
            ld      de, v3_t + 6    ; t_nk, t_nl
            ldi
            ldi
            ld      a, (v3_sfl)
            and     V3F_KEEP
            jr      z, vn_nk
            ld      hl, v3_c        ; a pause: the formants stay where they are
            ld      de, v3_t
            ldi
            ldi
            ldi
            jr      vn_e
vn_nk:
            ld      a, (v3_sfl)
            and     V3F_NEXT
            jr      z, vn_e
            ld      hl, (v3_cp)     ; aspiration: the next vowel's formants, if there is one
vn_look:
            ld      a, (hl)
            inc     hl
            cp      255
            jr      z, vn_e
            cp      V3_NVOWEL
            jr      nc, vn_look
            add     a, a
            add     a, V3_SEGIDX
            ld      l, a
            ld      h, V3D
            ld      a, (hl)
            inc     l
            ld      h, (hl)
            ld      l, a
            ld      a, h
            add     a, V3D
            ld      h, a
            ld      de, 9
            add     hl, de
            ld      de, v3_t
            ldi
            ldi
            ldi
vn_e:
            ld      a, (v3_init)    ; the first segment: the formants start there
            or      a
            jr      z, vn_done
            xor     a
            ld      (v3_init), a
            ld      a, (v3_sfl)
            and     V3F_KEEP
            jr      nz, vn_done
            ld      hl, v3_t
            ld      de, v3_c
            ldi
            ldi
            ldi
vn_done:
            or      a
            ret

; ---- V3_SLIDE n, s: v3_c+n moves to v3_t+n: by (the difference >> s) if that is not 0, else
; all the way (s 2: a quarter, all the way under 4; s 1: a half, all the way under 2)
            macro   V3_SLIDE n, sh
            ld      hl, v3_c + n
            ld      a, (v3_t + n)
            sub     (hl)
            jr      z, 3F
            ld      b, a
            jp      p, 1F
            neg
1:
            cp      1 << sh
            ld      a, b
            jr      c, 2F
            sra     a
            if sh == 2
            sra     a
            endif
2:
            add     a, (hl)
            ld      (hl), a
3:
            endm

; ---- v3_frame: the next frame. Carry: no more ----
v3_frame:
            ld      a, (v3_sn)
            or      a
            jr      nz, vf_have
            call    v3_nextseg
            ret     c
vf_have:
            ld      hl, v3_sn
            dec     (hl)
            V3_SLIDE 0, 2           ; the formants: a quarter of the way
            V3_SLIDE 1, 2
            V3_SLIDE 2, 2
            V3_SLIDE 3, 1           ; the levels: half
            V3_SLIDE 4, 1
            V3_SLIDE 5, 1
            ld      a, (v3_t + 6)   ; the noise: its kind if the segment has one, its level half
            or      a
            jr      z, vf_nk
            ld      (v3_c + 6), a
vf_nk:
            V3_SLIDE 7, 1
            ; the pitch: down a sample each time span frames have gone by tot times
            ld      a, (v3_fi)
            or      a
            jr      z, vf_p
            xor     a
            ld      (v3_fi), a
            jr      vf_pd
vf_p:
            ld      de, (v3_tot)
            ld      a, d
            or      e
            jr      z, vf_pd
            ld      hl, (v3_acc)
            ld      a, (v3_span)
            add     a, l
            ld      l, a
            jr      nc, vf_pa
            inc     h
vf_pa:
            or      a
            sbc     hl, de
            jr      c, vf_pb
            ld      a, (v3_per)
            inc     a
            ld      (v3_per), a
            jr      vf_pa
vf_pb:
            add     hl, de
            ld      (v3_acc), hl
vf_pd:
            ; the samples' code set for this frame
            ld      a, (v3_c)
            ld      (v3_i1 + 1), a
            ld      a, (v3_c + 1)
            ld      (v3_i2 + 1), a
            ld      a, (v3_c + 2)
            ld      (v3_i3 + 1), a
            ld      a, (v3_c + 6)   ; the noise loop: kind 0 the zero page
            add     a, V3_NK
            cp      V3_NK
            jr      nz, vf_k0
            ld      a, V3_ZERO
vf_k0:
            add     a, V3D
            ld      (v3_nk + 1), a
            ld      a, (v3_c + 7)   ; its level: 0 the zero page
            add     a, V3_NL
            cp      V3_NL
            jr      nz, vf_l0
            ld      a, V3_ZERO
vf_l0:
            add     a, V3D
            ld      (v3_nl + 1), a
            ld      a, (v3_sfl)     ; F1's fall: E1 at t (res 7,l), or nasal at t + 128 (set 7,l)
            and     V3F_NASAL
            ld      a, #BD
            jr      z, vf_e
            ld      a, #FD
vf_e:
            ld      (v3_f1e + 1), a
            push    iy
            ld      iyh, V3_FRAME / 4
            ld      a, (v3_regs)    ; the samples' registers
            ld      b, a
            ld      a, (v3_regs + 1)
            ld      c, a
            ld      a, (v3_regs + 2)
            ld      d, a
            ld      a, (v3_e)
            ld      e, a
            ld      a, (v3_bc)
            ld      ixl, a
; ---- a group of 4 samples: the formants' levels again, E at the next sample's place in the beat
v3_grp:
v3_perl:
            ld      a, 1            ; the beat's length + 1, less the count: t
            sub     ixl
            ld      l, a
            ld      h, V3D + V3_E23
v3_lb2:
            ld      a, 0            ; F2's level at the beat
            sub     (hl)
            jr      nc, vg_2
            xor     a
vg_2:
            add     a, V3D + V3_SINE
            ld      (v3_p2 + 1), a
            set     7, l
v3_lb3:
            ld      a, 0            ; F3's
            sub     (hl)
            jr      nc, vg_3
            xor     a
vg_3:
            add     a, V3D + V3_SINE
            ld      (v3_p3 + 1), a
v3_f1e:
            res     7, l            ; F1's: set 7,l when nasal
            ld      h, V3D + V3_E1
v3_lb1:
            ld      a, 0
            sub     (hl)
            jr      nc, vg_1
            xor     a
vg_1:
            add     a, V3D + V3_SINE
            ld      (v3_p1 + 1), a
; ---- a sample ----
v3_smp:
            dec     ixl             ; 2  the beat: at 0 it starts again
            jr      z, vs_beat      ; 2
vs_go:
            ld      h, V3RING       ; 2  the echo: half the dry sample 12 ago
            ld      a, e            ; 1
            sub     V3_ECHO         ; 2
            ld      l, a            ; 1
            ld      a, (hl)         ; 2
            sra     a               ; 2
            ld      iyl, a          ; 2
v3_nk:
            ld      h, 0            ; 2  the noise: its loop, then its level
            ld      l, e            ; 1
            ld      l, (hl)         ; 2
v3_nl:
            ld      h, 0            ; 2
            ld      a, (hl)         ; 2
            ld      ixh, a          ; 2
            ld      a, b            ; 1  F1
v3_i1:
            add     a, 0            ; 2
            ld      b, a            ; 1
            ld      l, a            ; 1
v3_p1:
            ld      h, 0            ; 2
            ld      a, ixh          ; 2
            add     a, (hl)         ; 2
            ld      ixh, a          ; 2
            ld      a, c            ; 1  F2 (less)
v3_i2:
            add     a, 0            ; 2
            ld      c, a            ; 1
            ld      l, a            ; 1
v3_p2:
            ld      h, 0            ; 2
            ld      a, ixh          ; 2
            sub     (hl)            ; 2
            ld      ixh, a          ; 2
            ld      a, d            ; 1  F3
v3_i3:
            add     a, 0            ; 2
            ld      d, a            ; 1
            ld      l, a            ; 1
v3_p3:
            ld      h, 0            ; 2
            ld      a, ixh          ; 2
            add     a, (hl)         ; 2  the dry sample: into the echo
            ld      h, V3RING       ; 2
            ld      l, e            ; 1
            ld      (hl), a         ; 2
            add     a, iyl          ; 2  the echo added
            V3_OUT
            inc     e               ; 1
            ld      a, e            ; 1
            and     3               ; 2
            jp      nz, v3_smp      ; 3
            dec     iyh             ; 2
            jp      nz, v3_grp      ; 3
            pop     iy              ; the frame done: the registers kept for the next
            ld      a, b
            ld      (v3_regs), a
            ld      a, c
            ld      (v3_regs + 1), a
            ld      a, d
            ld      (v3_regs + 2), a
            ld      a, e
            ld      (v3_e), a
            ld      a, ixl
            ld      (v3_bc), a
            or      a
            ret
; a beat: the phases 0, the levels the frame's, the count its length
vs_beat:
            ld      a, (v3_per)
            ld      ixl, a
            inc     a
            ld      (v3_perl + 1), a
            ld      a, (v3_c + 3)
            ld      (v3_lb1 + 1), a
            add     a, V3D + V3_SINE
            ld      (v3_p1 + 1), a
            ld      a, (v3_c + 4)
            ld      (v3_lb2 + 1), a
            add     a, V3D + V3_SINE
            ld      (v3_p2 + 1), a
            ld      a, (v3_c + 5)
            ld      (v3_lb3 + 1), a
            add     a, V3D + V3_SINE
            ld      (v3_p3 + 1), a
            xor     a
            ld      b, a
            ld      c, a
            ld      d, a
            jp      vs_go

; ---- the variables ----
v3_p0:      db      72              ; the beat at the start (samples: 7812.5 / 108 Hz)
v3_span:    db      9               ; and how much longer it is by the end
v3_cp:      dw      0               ; the next code
v3_sp:      dw      0               ; the segment
v3_sn:      db      0               ; its frames left
v3_sfl:     db      0               ; its flags
v3_first:   db      0               ; the next vowel is a word's first
v3_str:     db      0               ; this phoneme is stressed
v3_init:    db      0               ; no segment yet
v3_fi:      db      0               ; the first frame (the pitch stays)
v3_t:       ds      8               ; the targets: F1-F3 steps, levels, noise kind, noise level
v3_c:       ds      8               ; as they are now
v3_e1:      db      0               ; F1's E table: 0, or 128 nasal
v3_per:     db      0               ; the beat (samples)
v3_acc:     dw      0
v3_tot:     dw      0               ; the frames less one
v3_regs:    ds      3               ; the phases (B, C, D)
v3_e:       db      0               ; the noise and echo index (E)
v3_bc:      db      0               ; the beat's count (IXL)
