; v3vars.inc - CPC SPEECH v3's variables, IY+ (core.asm's, as in speech.asm, then v3's)
; (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
            ifndef  V3VARS_INC
            define  V3VARS_INC
V_P         equ     0               ; page P (its high byte)
V_OWN       equ     1               ; (the CPC ROM's slot)
V_MODE      equ     2
V_PH        equ     3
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
V_OUT       equ     24              ; (2) where the next code goes
V_DROM      equ     26              ; (the CPC: the data ROM's slot)
V_DESC      equ     27              ; (3: the CPC) the text's descriptor: its length, its address
V_PARM      equ     30              ; (2: the CPC) IX's word: V_DESC's address
V_SIZE      equ     32

; DIAGB colour: (the diagnostic build, -DDIAG) the border to a hardware colour; BC, AF kept
DG_RED      equ     #4C
DG_YELLOW   equ     #4A
DG_GREEN    equ     #52
DG_BLUE     equ     #55
DG_CYAN     equ     #53
DG_MAGENTA  equ     #4D
DG_WHITE    equ     #4B
            macro   DIAGB colour
            ifdef   DIAG
            push    bc
            ld      bc, #7F10
            out     (c), c
            ld      c, colour
            out     (c), c
            pop     bc
            endif
            endm
            endif
