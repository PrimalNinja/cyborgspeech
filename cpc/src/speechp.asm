; CPC SPEECH PLUS and XRAM - text to speech for the 6128 Plus, played by the ASIC's DMA in the
; background while BASIC carries on. One source, two builds:
;   SPEECHP.BIN (the Plus): the allophones in the cartridge, pages CART_FIRST on, three pitches
;     MEMORY &6FFD:LOAD"SPEECHP.BIN",&7B00:CALL &7B00
;   SPEECHX.BIN (-DXRAM, a Plus with a 512K expansion): the allophones in the expansion RAM, three
;     pitches in four moods (SPEECHX.BAS loads the voice into the pages first)
;     MEMORY &3FFF:LOAD"SPEECHX.BIN",&4000:CALL &8000
; The commands:
;   |SAY,"text"        say English text (returns at once; the next |SAY waits for this one)
;   |SAYP,"HH EH L OW" say phonemes (ARPAbet names, spaces between; , . ? are pauses)
;   |PITCH,n           0 low, 1 middle, 2 high for everything; 3 (the default) the tune of the
;                      sentence: the middle, rising on the last word before , or ?, falling at .
;   |HUSH              stop speaking now
;   |TALKING,@a%       a% = 1 while it is speaking, 0 when it has finished
;   |MOOD,n            (XRAM) 0 plain, 1 happy, 2 sad, 3 angry
; (c) 2026 Cyborg Unicorn Pty Ltd
;
; The DMA: three channels (AY registers 8, 9, 10), each a ring of LOAD R,volume then a NOP: one
; sample every two scan lines (7812.5 Hz). A ring is three thirds of 64 samples; at the end of
; each third channel 0 interrupts (IM 2, the Plus's vectors) and the third that has just played
; is filled again from the sound being said: the Plus - its cartridge page, with the upper ROM
; switched on and back as the firmware had it (the firmware keeps the gate array's setting in C',
; the ROM number at &B8D6); XRAM - its expansion page in at &4000, then &C0 again. The
; 300-a-second interrupts go to &0038 as before.
;
; Memory, the Plus:
;   &6FFE-&7AFF the rings (0 at &6FFE, 1 at &73FE, 2 at &77FE: REPEAT, then the thirds at
;               &7000 + &100 x third, + &400 for ring 1, + &800 for ring 2)
;   &7B00 page P: P+0 the way in (JP start), P+&0F0 the IM 2 vectors, P+&100 channels A and C's
;                 volumes, P+&200 B's, P+&300 the text, P+&400 the codes, P+&500 the sounds
;   &8100 the index, the variables, the interrupt's code, then the commands and the rules
; XRAM: P at &8000, the index at &8600, the interrupt's code after it, the rings at &8FFE,
;   &93FE, &97FE; the commands and the rules at &4000 (main RAM there whenever BASIC calls them;
;   everything the interrupt touches is above &8000, out of the window's way, and so is dma_go,
;   which puts the ASIC's registers over &4000-&7FFF)

            device  NOSLOT64K

TXT_OUTPUT  equ     #BB5A
KL_LOG_EXT  equ     #BCD1
ROMSEL      equ     #B8D6           ; the firmware's upper ROM number (KL ROM SELECT keeps it)

            IFDEF   XRAM
PAGEP       equ     #80
RING0       equ     #8FFE
RING1       equ     #93FE
RING2       equ     #97FE
THIRDS      equ     #90             ; the first third's page in ring 0
IDXORG      equ     #8600
            ELSE
PAGEP       equ     #7B
RING0       equ     #6FFE
RING1       equ     #73FE
RING2       equ     #77FE
THIRDS      equ     #70
IDXORG      equ     #8100
            ENDIF
IM2T        equ     PAGEP           ; the vectors: P+&0F0-&0F7
NSOUND      equ     44              ; sounds a pitch

; the variables, IY+ (as speech.asm's: core.asm uses them)
V_P         equ     0
V_OWN       equ     1
V_MODE      equ     2               ; |PITCH: 0-2, 3 the tune
V_PH        equ     3
V_DIR       equ     5
V_RULE      equ     6
V_LP        equ     8
V_LN        equ     10
V_MP        equ     11
V_MN        equ     13
V_RP        equ     14
V_RN        equ     16
V_PP        equ     17
V_PN        equ     19
V_NEXT      equ     20
V_POS       equ     22
V_OUT       equ     24
V_MAGIC     equ     26

            org     PAGEP * 256     ; the way in (CALL P); the vectors at P+&F0
            jp      start
            org     PAGEP * 256 + #100
            include "../build/gen/ptables.inc"      ; tab_ac, tab_b
            org     IDXORG
            IFDEF   XRAM
            include "../build/gen/xindex.inc"
            ELSE
            include "../build/gen/pindex.inc"
            ENDIF
vars:       ds      28
idx_base:   dw      0               ; the index of the sounds being said (the mood's)
; the player's state
busy:       db      0               ; 1 while speaking
pl_list:    dw      0               ; the next sound in the list
pl_ptr:     dw      0               ; the next byte of the sound (in its page, at &C000+)
pl_page:    db      0               ; its page (the Plus: its &DF number; XRAM: its &7Fxx byte)
ended:      db      0               ; 1 once the list has run out
tail:       db      0               ; the thirds played since then
third:      db      0               ; the third that plays next
endmark:    db      255
ext_ws:     ds      4               ; the firmware's, for the commands

; ======== the part the interrupt uses: never in the window at &4000 (XRAM) ========
; ---- the interrupt: channel 0 at the end of a third ----
isr_none:
            ei
            reti
isr:
            push    af
            push    bc
            push    de
            push    hl
            call    fill
            ld      a, (ended)
            or      a
            jr      z, isr_x
            ld      a, (tail)
            inc     a
            ld      (tail), a
            cp      4               ; the third the end was in has played
            call    nc, pl_stop
isr_x:
            pop     hl
            pop     de
            pop     bc
            pop     af
            ei
            reti

; dma_go: the ASIC unlocked, its page in (over &4000-&7FFF: so this is up here), IVR, the DMA
; from the rings' starts, IM 2, interrupts on
dma_go:
            ld      bc, #BC00
            ld      hl, unlock
            ld      e, 17
sp_ul:
            ld      a, (hl)
            out     (c), a
            inc     hl
            dec     e
            jr      nz, sp_ul
            ld      bc, #7FB8
            out     (c), c
            ld      a, #F0
            ld      (#6805), a      ; IVR: vectors from &F0, a DMA request cleared when taken
            ld      hl, RING0
            ld      (#6C00), hl
            ld      hl, RING1
            ld      (#6C04), hl
            ld      hl, RING2
            ld      (#6C08), hl
            xor     a
            ld      (#6C02), a
            ld      (#6C06), a
            ld      (#6C0A), a
            ld      a, 1
            ld      (busy), a
            ld      a, 7
            ld      (#6C0F), a      ; all three on together
            ld      bc, #7FA0
            out     (c), c
            im      2
            ei
            ret


; check_data: the sounds there? Their first and last pages start "SPCH" and the page's number
; (tools/mkspeech.js). Z: yes
check_data:
            di
            IFDEF   XRAM
            ld      a, #C4          ; page 0
            ld      e, 0
            call    cd_page
            jr      nz, cd_x
            ld      a, XPAGES - 1
            ld      e, a
            and     3
            add     a, #C4
            ld      d, a
            ld      a, e
            and     #1C
            add     a, a
            or      d               ; &C4 + (n AND 3) + 8 x (n \ 4)
            call    cd_page
cd_x:
            ld      bc, #7FC0
            out     (c), c
            ELSE
            exx
            ld      a, c
            res     3, a            ; the upper ROM on
            out     (c), a
            exx
            ld      a, 128 + CART_FIRST
            ld      e, CART_FIRST
            call    cd_page
            jr      nz, cd_x
            ld      a, 128 + CART_FIRST + CART_PAGES - 1
            ld      e, CART_FIRST + CART_PAGES - 1
            call    cd_page
cd_x:
            push    af
            ld      a, (ROMSEL)
            ld      b, #DF
            out     (c), a
            exx
            out     (c), c
            exx
            pop     af
            ENDIF
            ei
            ret
; A: the page's selector, E its number -> Z if it is ours
cd_page:
            IFDEF   XRAM
            ld      b, #7F
            out     (c), a
            ld      hl, #4000
            ELSE
            ld      b, #DF
            out     (c), a
            ld      hl, #C000
            ENDIF
            ld      a, e
            ld      (cd_num), a
            ld      de, cd_sig
            ld      b, 4
cd_1:
            ld      a, (de)
            cp      (hl)
            ret     nz
            inc     de
            inc     hl
            djnz    cd_1
            ld      a, (cd_num)
            cp      (hl)
            ret
cd_sig:     db      "SPCH"
cd_num:     db      0

; pl_stop: the DMA off, the AY quiet, IM 1 (interrupts off)
pl_stop:
            ld      bc, #7FB8
            out     (c), c
            xor     a
            ld      (#6C0F), a
            ld      bc, #7FA0
            out     (c), c
            call    psg_quiet
            im      1
            xor     a
            ld      (busy), a
            ret

psg_quiet:
            ld      a, 8
            ld      c, 0
            call    psg
            ld      a, 9
            call    psg
            ld      a, 10
; psg: AY register A = C
psg:
            push    bc
            ld      b, #F7
            ld      e, c
            ld      c, #82
            out     (c), c
            ld      b, #F4
            out     (c), a
            ld      bc, #F6C0
            out     (c), c
            ld      bc, #F600
            out     (c), c
            ld      b, #F4
            out     (c), e
            ld      bc, #F680
            out     (c), c
            ld      bc, #F600
            out     (c), c
            pop     bc
            ret

; ---- fill: the next third (third) filled from the sounds, the upper ROM on for it and put back
; as it was (the firmware keeps the gate array's setting in C') ----
fill:
            IFDEF   XRAM
            ld      a, (pl_page)    ; the sound's page in at &4000
            ld      b, #7F
            out     (c), a
            ELSE
            exx
            ld      a, c
            res     3, a            ; the upper ROM on
            out     (c), a
            exx
            ld      a, (pl_page)
            ld      b, #DF
            out     (c), a
            ENDIF
            ld      a, (third)
            add     a, THIRDS
            ld      b, a
            ld      c, 0            ; BC: the third's first entry in ring 0
            ld      de, (pl_ptr)
fl_loop:
            ld      a, (de)
            cp      255
            jr      z, fl_next
            inc     de
fl_put:
            ld      l, a
            ld      h, high tab_ac
            ld      a, (hl)
            ld      (bc), a         ; A (ring 0)
            set     3, b
            ld      (bc), a         ; C (ring 2)
            res     3, b
            set     2, b
            inc     h
            ld      a, (hl)
            ld      (bc), a         ; B (ring 1)
            res     2, b
            ld      a, c
            add     a, 4
            ld      c, a
            jr      nz, fl_loop
            ld      (pl_ptr), de
            ld      a, (third)      ; the next third
            inc     a
            cp      3
            jr      c, fl_t
            xor     a
fl_t:
            ld      (third), a
            IFDEF   XRAM
            ld      bc, #7FC0       ; the main RAM back
            out     (c), c
            ELSE
            ld      a, (ROMSEL)     ; the ROM put back
            ld      b, #DF
            out     (c), a
            exx
            out     (c), c
            exx
            ENDIF
            ret
; the sound has ended: the next one from the list (its page in), or silence at the end
fl_next:
            ld      a, (ended)
            or      a
            jr      nz, fl_quiet
            ld      hl, (pl_list)
            ld      a, (hl)
            cp      255
            jr      z, fl_end
            inc     hl
            ld      (pl_list), hl
            ld      l, a            ; its index entry: idx_base + 3 x the sound
            ld      h, 0
            ld      d, h
            ld      e, l
            add     hl, hl
            add     hl, de
            ld      de, (idx_base)
            add     hl, de
            ld      a, (hl)
            ld      (pl_page), a
            push    bc
            IFDEF   XRAM
            ld      b, #7F
            ELSE
            ld      b, #DF
            ENDIF
            out     (c), a
            pop     bc
            inc     hl
            ld      e, (hl)
            inc     hl
            ld      d, (hl)
            jr      fl_loop
fl_end:
            ld      a, 1
            ld      (ended), a
fl_quiet:
            xor     a               ; volumes 0
            jr      fl_put


            IFDEF   XRAM
            assert  $ <= RING0
            org     #4000
            ENDIF
; ---- the start: the commands set up, the rings made ----
start:
            call    check_data      ; the sounds not there: no commands (they would play noise)
            jr      z, st_ok
            ld      hl, msg_nodata
            jp      print
            IFDEF   XRAM
msg_nodata: db      " CPC Speech XRAM: no voice in the", 13, 10
            db      " expansion RAM (RUN", 34, "SPEECHX.BAS", 34, ")", 13, 10
            db      " It needs 576K, on a 6128 Plus", 13, 10, 0
            ELSE
msg_nodata: db      " CPC Speech Plus: no sounds in the", 13, 10
            db      " cartridge (pages 8-14: SPEECH.CPR)", 13, 10, 0
            ENDIF
st_ok:
            ld      bc, rsx_table
            ld      hl, ext_ws
            call    KL_LOG_EXT
            ld      iy, vars
            ld      (iy+V_P), PAGEP
            ld      (iy+V_MODE), 3
            ld      (iy+V_MAGIC), #5A
            IFDEF   XRAM
            ld      hl, xsnd_index
            ELSE
            ld      hl, psnd_index
            ENDIF
            ld      (idx_base), hl
            xor     a
            ld      (busy), a
            ; the rings: REPEAT 4095, 192 x (LOAD R,0 then NOP), the thirds' ends marked
            ld      hl, RING0
            ld      d, 8
            ld      bc, #1010       ; channel 0: INT, INT, LOOP + INT
            ld      e, #11
            call    mk_ring
            ld      hl, RING1
            ld      d, 9
            ld      bc, #0000
            ld      e, #01
            call    mk_ring
            ld      hl, RING2
            ld      d, 10
            ld      bc, #0000
            ld      e, #01
            call    mk_ring
            ld      hl, signon
            jp      print
            IFDEF   XRAM
signon:     db      " CPC Speech XRAM 1.0", 13, 10, 0
            ELSE
signon:     db      " CPC Speech Plus 1.0", 13, 10, 0
            ENDIF

; hl a ring, d its register, b / c / e the ends of the thirds (the low byte of a &40xx)
mk_ring:
            ld      (hl), #FF       ; REPEAT 4095
            inc     hl
            ld      (hl), #2F
            inc     hl
            ld      a, b
            call    mk_third
            ld      a, c
            call    mk_third
            ld      a, e
mk_third:
            push    bc
            ld      b, 64
mk_t1:
            ld      (hl), 0         ; LOAD R,0
            inc     hl
            ld      (hl), d
            inc     hl
            ld      (hl), 0         ; NOP (&4000), the last one the third's end
            ld      c, a
            ld      a, b
            dec     a
            ld      a, c
            jr      nz, mk_t2
            ld      (hl), a
mk_t2:
            inc     hl
            ld      (hl), #40
            inc     hl
            djnz    mk_t1
            pop     bc
            ret

rsx_table:  dw      rsx_names
            jp      cmd_say
            jp      cmd_sayp
            jp      cmd_pitch
            jp      cmd_hush
            jp      cmd_talking
            IFDEF   XRAM
            jp      cmd_mood
            ENDIF
rsx_names:  db      "SA", "Y" + #80
            db      "SAY", "P" + #80
            db      "PITC", "H" + #80
            db      "HUS", "H" + #80
            db      "TALKIN", "G" + #80
            IFDEF   XRAM
            db      "MOO", "D" + #80
            ENDIF
            db      0

print:
            ld      a, (hl)
            or      a
            ret     z
            call    TXT_OUTPUT
            inc     hl
            jr      print

; ---- the commands ----
cmd_say:
            cp      1
            jr      nz, say_bad
            push    iy
            ld      iy, vars
            call    wait_done
            call    get_text
            call    translate
            call    speak
            pop     iy
            ret
say_bad:
            ld      hl, msg_say
            jp      print
msg_say:    db      "Use |SAY,", 34, "text", 34, 13, 10, 0

cmd_sayp:
            cp      1
            jr      nz, sayp_bad
            push    iy
            ld      iy, vars
            call    wait_done
            call    get_text
            call    phonemes
            call    speak
            pop     iy
            ret
sayp_bad:
            ld      hl, msg_sayp
            jp      print
msg_sayp:   db      "Use |SAYP,", 34, "HH EH L OW", 34, 13, 10, 0

cmd_pitch:
            cp      1
            jr      nz, pitch_bad
            ld      a, (ix+0)
            cp      4
            jr      nc, pitch_bad
            ld      (vars+V_MODE), a
            ret
pitch_bad:
            ld      hl, msg_pitch
            jp      print
msg_pitch:  db      "Use |PITCH,n (0 low, 1 middle, 2 high, 3 the tune)", 13, 10, 0

cmd_hush:
            di
            ld      a, (busy)
            or      a
            call    nz, pl_stop
            ei
            ret

cmd_talking:
            cp      1
            ret     nz
            ld      l, (ix+0)
            ld      h, (ix+1)
            ld      a, (busy)
            ld      (hl), a
            inc     hl
            ld      (hl), 0
            ret

            IFDEF   XRAM
; |MOOD,n: 0 plain, 1 happy, 2 sad, 3 angry (from the next |SAY)
cmd_mood:
            cp      1
            jr      nz, mood_bad
            ld      a, (ix+0)
            cp      4
            jr      nc, mood_bad
            push    af
            call    wait_done
            pop     af
            ld      hl, xsnd_index
            ld      de, NSOUND * 3 * 3      ; a mood: three pitches of sounds
            or      a
mood_1:
            jr      z, mood_2
            add     hl, de
            dec     a
            jr      mood_1
mood_2:
            ld      (idx_base), hl
            ret
mood_bad:
            ld      hl, msg_mood
            jp      print
msg_mood:   db      "Use |MOOD,n (0 plain, 1 happy, 2 sad, 3 angry)", 13, 10, 0
            ENDIF

; wait_done: until the last |SAY has finished
wait_done:
            ei
            ld      a, (busy)
            or      a
            ret     z
            halt
            jr      wait_done

; ---- out_*: the codes as the rules give them, in P+&400 (at most 250, then 255); speak makes
; them into sounds with their pitches ----
out_start:
            ld      a, (iy+V_P)
            add     a, 4
            ld      (iy+V_OUT+1), a
            ld      (iy+V_OUT), 0
            ret
out_code:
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
out_end:
            ld      l, (iy+V_OUT)
            ld      h, (iy+V_OUT+1)
            ld      (hl), 255
            ret

            include "core.asm"

; ---- intone: the codes (P+&400) to the sounds (P+&500): each word in its pitch, the pauses as
; gaps, the ramps at the start and the end. A sound: its code + 44 x its pitch ----
intone:
            ld      h, PAGEP + 4
            ld      l, 0
            ld      d, PAGEP + 5
            ld      e, 0
            ld      a, PH_UP + NSOUND
            call    emit
in_loop:
            ld      a, (hl)
            cp      255
            jr      z, in_end
            cp      PH_WORD
            jr      c, in_word
            ; a pause: its gaps
            inc     hl
            ld      b, 1
            jr      z, in_gaps
            ld      b, 6
            cp      PH_COMMA
            jr      z, in_gaps
            ld      b, 12
in_gaps:
            ld      a, PH_GAP + NSOUND
            call    emit
            djnz    in_gaps
            jr      in_loop
in_word:
            call    word_pitch      ; C = 44 x the pitch
in_w1:
            ld      a, (hl)
            cp      PH_WORD
            jr      nc, in_loop     ; a pause or the end
            add     a, c
            call    emit
            inc     hl
            jr      in_w1
in_end:
            ld      a, PH_DOWN + NSOUND
            call    emit
            ld      a, 255
            ld      (de), a
            ret
emit:
            push    af
            ld      a, e
            cp      250
            jr      nc, em_x
            pop     af
            ld      (de), a
            inc     e
            ret
em_x:
            pop     af
            ret

; word_pitch: HL a word's first code -> C its pitch x 44 (|PITCH, or the tune: the word's end
; looked at - before , or ? high, before . or the end low, otherwise the middle)
word_pitch:
            ld      a, (iy+V_MODE)
            cp      3
            jr      c, wp_set
            push    hl
wp_1:
            ld      a, (hl)         ; to the word's end
            inc     hl
            cp      PH_WORD
            jr      c, wp_1
wp_2:
            cp      255             ; the pauses after it
            jr      z, wp_low
            cp      PH_COMMA
            jr      z, wp_high
            cp      PH_ASK
            jr      z, wp_high
            cp      PH_STOP
            jr      z, wp_low
            cp      PH_WORD
            jr      c, wp_mid       ; another word: the middle
            ld      a, (hl)
            inc     hl
            jr      wp_2
wp_low:
            xor     a
            jr      wp_x
wp_mid:
            ld      a, 1
            jr      wp_x
wp_high:
            ld      a, 2
wp_x:
            pop     hl
wp_set:
            ld      c, 0
            or      a
            ret     z
            ld      c, NSOUND
            dec     a
            ret     z
            ld      c, NSOUND * 2
            ret

; ---- speak: the sounds made, the rings filled, the DMA started, back to BASIC ----
speak:
            push    iy
            call    intone
            pop     iy
            di
            ld      hl, (PAGEP + 5) * 256
            ld      (pl_list), hl
            ld      hl, endmark     ; the first byte read starts the first sound
            ld      (pl_ptr), hl
            xor     a
            ld      (ended), a
            ld      (tail), a
            ld      (third), a
            call    fill            ; all three thirds
            call    fill
            call    fill
            ; the vectors: DMA 2, DMA 1 (not used), DMA 0, the 300 a second
            ld      hl, isr_none
            ld      (IM2T * 256 + #F0), hl
            ld      (IM2T * 256 + #F2), hl
            ld      hl, isr
            ld      (IM2T * 256 + #F4), hl
            ld      hl, #0038
            ld      (IM2T * 256 + #F6), hl
            ld      a, IM2T
            ld      i, a
            ; the AY: tones and noise off, the volumes 0
            ld      a, 7
            ld      c, #3F
            call    psg
            call    psg_quiet
            jp      dma_go

unlock:     db      #FF, #00, #FF, #77, #B3, #51, #A8, #D4, #62, #39, #9C, #46, #2B, #15, #8A, #CD, #EE

            include "../build/gen/rules.inc"
the_end:
            IFDEF   XRAM
            assert  the_end <= #8000        ; in the window's place (main RAM there for commands)
            savebin "SPEECHX.BIN", #4000, RING0 - #4000
            ELSE
            assert  the_end <= #A67B        ; under HIMEM (a 6128 with AMSDOS)
            savebin "SPEECHP.BIN", #7B00, the_end - #7B00
            ENDIF
