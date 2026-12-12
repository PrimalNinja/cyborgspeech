; sayzxn.asm - CPC SPEECH v3 on the ZX Spectrum Next: the dot command SAY
;   .SAY text            say English text (any words: the NRL letter-to-sound rules)
;   .SAY -p HH EH L OW   say phonemes (ARPAbet names, spaces between; , and . are pauses)
;   .SAY -h n text       the pitch: n Hz (62-250; 108 when not given), then the text (or -p ...)
; CAPS SHIFT + SPACE stops it. It returns when it has finished speaking.
; (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
;
; The voice is made as it is heard (src/v3core.asm: 7812.5 samples a second) and played by the
; DMA through the DAC (port #DF) from a 2K ring the DMA goes round by itself (875kHz / 112).
;
; The file SAY (in C:/DOT) is this 8K, then the voice's tables (build/gen/v3data.bin, 16K),
; which this reads from its own file (M_GETHANDLE, F_READ: NextZXOS leaves it open after the 8K).
; Memory: three 8K pages from NextZXOS's allocator (IDE_BANK through M_P3DOS, on BASIC's stack),
; given back at the end. The rest runs on a stack in this 8K. While it speaks (interrupts off,
; 28MHz) the pages are in slots 5-7:
;   #A000-#A7FF the DMA's ring    #A800 the echo    #AD00 the text made ready
;   #AE00-#AFFF the codes         #C000-#FFFF the tables (V3D #C0)
; and slots 5-7, the CPU speed and NextReg 8 are put back as they were.

            device  ZXSPECTRUMNEXT
V3D         equ     #C0
V3RING      equ     #A8
V3P         equ     #AA
RINGHI      equ     #A0             ; the DMA's ring, #A000-#A7FF
RATE        equ     112             ; the DMA's prescaler: 875000 / 112 = 7812.5 a second
            include "../../cpc/build/gen/v3tab.inc"   ; <--- CHANGED: the shared files are under cpc/

; NREG r: NextReg r = A (through ports #243B / #253B; BC and A kept)
            macro   NREG r
            push    bc
            push    af
            ld      bc, #243B
            ld      a, r
            out     (c), a
            inc     b
            pop     af
            out     (c), a
            pop     bc
            endm

; a sample to the ring (HL' the next place): 0-255 for the DAC
            macro   V3_OUT
            exx
            xor     #80
            ld      (hl), a
            inc     hl
            res     3, h            ; #A800 -> #A000
            exx
            endm

            org     #2000
say:
            ld      (sz_args), hl
            ld      (sz_bsp), sp
            ld      iy, #5C3A
            call    sz_cmdline      ; the words into sz_text, the options taken
            ld      a, (sz_tlen)
            or      a
            jr      nz, sz_have
            ld      hl, sz_m_use    ; nothing to say: how it is used
            call    sz_print
            or      a
            ret
sz_have:
            ld      b, 3            ; three pages
sz_alloc:
            push    bc
            call    sz_page
            pop     bc
            jp      nc, sz_nomem
            djnz    sz_alloc
            ; the tables: from this file, 1K at a time, into the second and third pages (at slot 7).
            ; From here the stack is in this 8K (BASIC's may be in slot 7)
            ld      sp, sz_stack
            rst     #08
            db      #8D             ; M_GETHANDLE: A = this file's handle, after its first 8K
            ld      (sz_hdl), a
            ld      a, 1
            ld      (sz_pgi), a     ; page 1 first
            ld      de, #E000
            ld      (sz_dst), de
            ld      hl, V3_SIZE
            ld      (sz_left), hl
sz_rd:
            ld      hl, (sz_left)
            ld      a, h
            or      l
            jr      z, sz_rdone
            ld      bc, 1024
            or      a
            sbc     hl, bc
            jr      nc, sz_rd1
            ld      bc, (sz_left)   ; the last, shorter
            ld      hl, 0
sz_rd1:
            ld      (sz_left), hl
            ld      (sz_n), bc
            ld      a, (sz_hdl)
            ld      hl, sz_buf
            rst     #08
            db      #9D             ; F_READ: A = handle, HL = where, BC = how many
            jp      c, sz_short
            ld      hl, (sz_n)
            or      a
            sbc     hl, bc
            jp      nz, sz_short
            di                      ; the page in slot 7 for the copy
            ld      a, #57
            call    sz_rdreg
            ld      (sz_r57), a
            ld      a, (sz_pgi)
            ld      e, a
            ld      d, 0
            ld      hl, sz_pages
            add     hl, de
            ld      a, (hl)
            NREG    #57
            ld      hl, sz_buf
            ld      de, (sz_dst)
            ld      bc, (sz_n)
            ldir
            ld      a, (sz_r57)
            NREG    #57
            ei
            ld      a, d            ; past #FFFF: the next page
            or      e
            jr      nz, sz_rd2
            ld      hl, sz_pgi
            inc     (hl)
            ld      de, #E000
sz_rd2:
            ld      (sz_dst), de
            jp      sz_rd
sz_rdone:
            ; ---- speaking: our pages in slots 5-7, 28MHz, interrupts off ----
            di
            ld      a, #07
            call    sz_rdreg
            ld      (sz_r07), a
            ld      a, #08
            call    sz_rdreg
            ld      (sz_r08), a
            ld      a, #55
            call    sz_rdreg
            ld      (sz_r55), a
            ld      a, #56
            call    sz_rdreg
            ld      (sz_r56), a
            ld      a, #57
            call    sz_rdreg
            ld      (sz_r57), a
            ld      a, (sz_pages)
            NREG    #55
            ld      a, (sz_pages + 1)
            NREG    #56
            ld      a, (sz_pages + 2)
            NREG    #57
            ld      a, 3            ; 28MHz
            NREG    #07
            ld      a, (sz_r08)
            or      #08             ; the DACs on
            NREG    #08
            ld      hl, RINGHI * 256    ; the ring: silence
            ld      de, RINGHI * 256 + 1
            ld      bc, 2047
            ld      (hl), 128
            ldir
            ld      hl, sz_dma      ; the DMA going round it
            ld      b, sz_dmae - sz_dma
            ld      c, #6B
            otir
            ; the text to codes
            ld      iy, sz_vars
            ld      (iy+V_P), V3P
            ld      ix, sz_desc
            ld      a, (sz_mode)
            or      a
            jr      nz, sz_ph
            call    v3_text
            jr      sz_coded
sz_ph:
            call    v3_phon
sz_coded:
            ld      hl, (V3P + 4) * 256
            call    v3_start
            call    sz_pos          ; the first sample a little ahead of the DMA
            ld      de, 64
            add     hl, de
            ld      a, h
            and     7
            or      RINGHI
            ld      h, a
            exx                     ; HL': where the samples go
            ld      hl, 0
            ld      (sz_quiet), hl
sz_frame:
            call    sz_room         ; room for a frame (80 samples) behind where the DMA reads
            call    sz_brk
            jr      z, sz_end
            call    v3_frame
            jr      nc, sz_frame
sz_end:
            ; then silence, until all of it has been played (the whole ring silent)
            call    sz_room
            exx
            ld      b, V3_FRAME
sz_q:
            ld      (hl), 128
            inc     hl
            res     3, h
            djnz    sz_q
            exx
            ld      hl, (sz_quiet)
            ld      de, V3_FRAME
            add     hl, de
            ld      (sz_quiet), hl
            ld      de, 2048
            or      a
            sbc     hl, de
            jr      c, sz_end
            ld      a, #83          ; the DMA off
            out     (#6B), a
            ld      a, (sz_r08)     ; all as it was
            NREG    #08
            ld      a, (sz_r07)
            NREG    #07
            ld      a, (sz_r55)
            NREG    #55
            ld      a, (sz_r56)
            NREG    #56
            ld      a, (sz_r57)
            NREG    #57
            ld      sp, (sz_bsp)
            ld      iy, #5C3A
            ei
            call    sz_freeall
            or      a
            ret

sz_dma:
            db      #83                         ; off
            db      #7D, #00, RINGHI, #00, #08  ; WR0: A to B, from the ring, 2048 bytes
            db      #54, #02                    ; WR1: A memory, going up
            db      #68, #22, RATE              ; WR2: B a port, fixed; the prescaler
            db      #CD, #DF, #00               ; WR4: burst; B is port #DF (the DAC)
            db      #A2                         ; WR5: round again at the end
            db      #CF                         ; load
            db      #87                         ; on
sz_dmae:

; sz_pos: HL = where in the ring the DMA is reading
sz_pos:
            ld      bc, #006B
            ld      a, #BB          ; read mask: port A's address
            out     (c), a
            ld      a, #18
            out     (c), a
            ld      a, #A7          ; start the read
            out     (c), a
            in      l, (c)
            in      a, (c)
            and     7
            or      RINGHI
            ld      h, a
            ret

; sz_room: waits until there are 80 places free behind where the DMA reads (32 kept clear)
sz_room:
            call    sz_pos
            exx
            push    hl
            exx
            pop     de              ; DE: where the next sample goes
            or      a
            sbc     hl, de          ; read - write
            ld      a, h
            and     7
            ld      h, a
            ld      de, V3_FRAME + 32
            or      a
            sbc     hl, de
            jr      c, sz_room
            ret

; sz_brk: Z when CAPS SHIFT and SPACE are both held
sz_brk:
            ld      a, #FE
            in      a, (#FE)
            ld      b, a
            ld      a, #7F
            in      a, (#FE)
            or      b
            and     1
            ret

; sz_rdreg: A = NextReg A's value
sz_rdreg:
            ld      bc, #243B
            out     (c), a
            inc     b
            in      a, (c)
            ret

; sz_page: one 8K page from NextZXOS (IDE_BANK: H = 0 a ZX page, L = 1 allocate), into
; sz_pages; carry set when it got one
sz_page:
            ld      hl, #0001
            exx
            ld      de, #01BD
            ld      c, 7
            rst     #08
            db      #94             ; M_P3DOS
            ret     nc
            ld      a, (sz_np)
            ld      c, a
            ld      b, 0
            ld      hl, sz_pages
            add     hl, bc
            ld      (hl), e
            inc     a
            ld      (sz_np), a
            scf
            ret
; sz_freeall: the pages given back (IDE_BANK: L = 3 free, E = the page)
sz_freeall:
            ld      a, (sz_np)
            or      a
            ret     z
            dec     a
            ld      (sz_np), a
            ld      c, a
            ld      b, 0
            ld      hl, sz_pages
            add     hl, bc
            ld      e, (hl)
            ld      hl, #0003
            exx
            ld      de, #01BD
            ld      c, 7
            rst     #08
            db      #94
            jr      sz_freeall

sz_nomem:
            ld      hl, sz_m_mem
            jr      sz_fail
sz_short:
            ld      hl, sz_m_short
; sz_fail: the esxDOS error return with the message HL (bit 7 on its last character)
sz_fail:
            ld      sp, (sz_bsp)
            ld      (sz_err), hl
            ld      iy, #5C3A
            ei
            call    sz_freeall
            ld      hl, (sz_err)
            xor     a
            scf
            ret

; sz_print: the text HL (0 ended) on the screen (the ROM's channel 2)
sz_print:
            push    hl
            ld      a, 2
            rst     #18
            dw      #1601           ; CHAN-OPEN
            pop     hl
sz_pr1:
            ld      a, (hl)
            or      a
            ret     z
            push    hl
            rst     #10
            pop     hl
            inc     hl
            jr      sz_pr1

; sz_cmdline: the arguments (sz_args) to sz_text (at most 250 characters, up to 0, #0D or a ':'
; outside quotes); -p: phonemes; -h n: the pitch
sz_cmdline:
            xor     a
            ld      (sz_tlen), a
            ld      (sz_mode), a
            ld      hl, (sz_args)
            ld      a, h
            or      l
            ret     z
sz_opt:
            call    sz_skipsp
            ld      a, (hl)
            cp      "-"
            jr      nz, sz_copy
            inc     hl
            ld      a, (hl)
            inc     hl
            or      #20
            cp      "p"
            jr      nz, sz_o1
            ld      a, 1
            ld      (sz_mode), a
            jr      sz_opt
sz_o1:
            cp      "h"
            jr      nz, sz_opt      ; (any other option: skipped)
            call    sz_skipsp
            ld      de, 0           ; the number
sz_num:
            ld      a, (hl)
            sub     "0"
            jr      c, sz_ndone
            cp      10
            jr      nc, sz_ndone
            inc     hl
            push    hl
            ld      h, d
            ld      l, e
            add     hl, hl
            add     hl, hl
            add     hl, de
            add     hl, hl          ; * 10
            ld      e, a
            ld      d, 0
            add     hl, de
            ex      de, hl
            pop     hl
            jr      sz_num
sz_ndone:
            push    hl
            call    v3_pitch
            jr      nc, sz_np0
            ld      (v3_p0), a
            ld      a, b
            ld      (v3_span), a
sz_np0:
            pop     hl
            jr      sz_opt
sz_copy:
            ld      de, sz_text
            ld      bc, 250 * 256   ; B: room, C: 1 inside quotes
sz_c1:
            ld      a, (hl)
            or      a
            jr      z, sz_cend
            cp      #0D
            jr      z, sz_cend
            cp      34
            jr      nz, sz_c2
            ld      a, c
            xor     1
            ld      c, a
            ld      a, 34
            jr      sz_c3
sz_c2:
            cp      ":"
            jr      nz, sz_c3
            bit     0, c
            jr      z, sz_cend
sz_c3:
            ld      (de), a
            inc     hl
            inc     de
            djnz    sz_c1
sz_cend:
            ld      a, e
            sub     low sz_text
            ld      (sz_tlen), a
            ld      (sz_desc + 2), a
            ret
sz_skipsp:
            ld      a, (hl)
            cp      " "
            ret     nz
            inc     hl
            jr      sz_skipsp

sz_m_use:   db      "SAY text  (or -p phonemes;", 13, " -h Hz the pitch)", 13, 0
sz_m_mem:   db      "No free 8K pages (IDE_BAN", "K" + #80
sz_m_short: db      "SAY's tables are not all in i", "t" + #80

            include "../../cpc/src/v3core.asm"        ; <--- CHANGED
            include "../../cpc/src/v3front.asm"       ; <--- CHANGED
            include "../../cpc/build/gen/rules.inc"   ; <--- CHANGED

; ---- the variables ----
sz_args:    dw      0
sz_bsp:     dw      0
sz_err:     dw      0
sz_hdl:     db      0
sz_np:      db      0
sz_pages:   ds      3
sz_pgi:     db      0
sz_dst:     dw      0
sz_left:    dw      0
sz_n:       dw      0
sz_quiet:   dw      0
sz_r07:     db      0
sz_r08:     db      0
sz_r55:     db      0
sz_r56:     db      0
sz_r57:     db      0
sz_mode:    db      0               ; 0 text, 1 phonemes
sz_tlen:    db      0
sz_desc:    dw      sz_desc + 2     ; IX: the descriptor (the length, the text's address)
            db      0
            dw      sz_text
sz_vars:    ds      V_SIZE
sz_text:    ds      251
sz_buf:     ds      1024
            ds      96
sz_stack:
sz_end8k:
            assert  sz_end8k <= #4000
            ds      #4000 - $
            incbin  "../../cpc/build/gen/v3data.bin"  ; <--- CHANGED
sz_file_end:
            savebin "../build/SAY", #2000, sz_file_end - #2000
