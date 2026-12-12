; build/gen/v3tab.inc - made by tools/v3model.py: where things are in v3data.bin (pages from
; its start, which is at page V3D)
V3_SIG EQU 19         ; (bytes) "S3DT", the format
V3_SEGIDX EQU 24      ; (bytes) each code's first segment: 45 words, offsets from the start
V3_ZERO EQU 4
V3_SINE EQU 4          ; + level (level 0 is the zero page)
V3_NL EQU 35          ; + level (1-15)
V3_NK EQU 50          ; + kind (1-7)
V3_E1 EQU 58          ; F1 at 0, F1 nasal at 128
V3_E23 EQU 59         ; F2 at 0, F3 at 128
V3_LADDER EQU 60
V3_STEPS EQU 61
V3_SIZE EQU 16384
V3_FRAME EQU 80
V3_ECHO EQU 12
V3_SEGLEN EQU 14
