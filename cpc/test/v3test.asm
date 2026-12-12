; test/v3test.asm - CPC SPEECH v3 on its own, for tools/v3check.py: the text's descriptor at
; #2FF4 (IX at #2FF0), the variables at #3F00, page P #B0 (the text #B300, the codes #B400), the
; echo at #BF00, the data at #C000; the samples out to port #99. Ends on HALT.
            device  zxspectrum48
V3D         equ     #C0
V3RING      equ     #BF
V3P         equ     #B0
            include "../build/gen/v3tab.inc"
            macro   V3_OUT
            out     (#99), a        ; tools/v3check.py takes the samples from port #99
            endm
            org     #4000
start:
            di
            ld      sp, #4000
            ld      iy, #3F00
            ld      (iy+V_P), V3P
            ld      ix, #2FF0
            call    v3_text
            ld      hl, (V3P + 4) * 256
            call    v3_start
frames:
            call    v3_frame
            jr      nc, frames
            halt
            include "../src/v3core.asm"
            include "../src/v3front.asm"
            include "../build/gen/rules.inc"
code_end:
            savebin "../build/v3test.bin", start, code_end - start
