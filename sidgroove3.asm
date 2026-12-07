; ===========================================================================
;  SIDGROOVE v0.3 - sample groovebox for the C64 (PAL, SID 8580)
;
;  4 tracks x 16 steps: AMEN (sliced break), PAD (chord loops), BASS (voice 1),
;  SYNTH (voice 2). 16 patterns with sound snapshots, 8 scenes (pattern chains),
;  performance page with joystick and momentary effects, disk save/load,
;  MIDI clock out (TeensyROM MIDI emulation).
;
;  Build:  python3 tools/gen_data3.py
;          python3 tools/asm6502.py sidgroove3.asm sidgroove3.prg
;  (ACME syntax)
;
;  Memory:  $0801-$3fff code      $4000-$adff samples
;           $ae00-$bdff project (patterns, sounds, scenes) - saved to disk
;           $c000-$cfff tables    $e000-$f6ff runtime tables (under KERNAL)
; ===========================================================================

        !cpu 6502
        !to "sidgroove3.prg", cbm

SID     = $d400
SCREEN  = $0400
COLRAM  = $d800
NMI_ZP  = $10                   ; sample player lives in zero page
OUT_MAX = 20                    ; room for the output variant inside the player

VOLPG   = $e0                   ; 17 gain pages $e000-$f0ff (built at start)
OUTTAB  = $f100                 ; mix -> output register value
CLIP_T  = $f200                 ; track clipboard
CLIP_P  = $f300                 ; pattern clipboard (2 pages)
ZPSAVE  = $f500                 ; our zero page during disk access
ZPKERN  = $f600                 ; KERNAL zero page as it was at start
SQ1_LO  = $f700                 ; quarter square tables (built at start)
SQ1_HI  = $f900
SQ2_LO  = $fb00
SQ2_HI  = $fd00

; zero page
i_ptr   = $02                   ; interrupt side
i_ptr2  = $04
m_ptr   = $06                   ; main loop side
m_col   = $08
m_str   = $0a
m_ptr2  = $0c

; screen
GRID_ROW = 3
GRID_COL = 8
INSP_ROW = 8
MSG_ROW  = 24

; key codes (matrix row*8 + column), +$80 = SHIFT, +$40 = C=
K_DEL = 0
K_RET = 1
K_CRH = 2                       ; CRSR left/right = "+"
K_F7  = 3
K_F1  = 4
K_F3  = 5
K_F5  = 6
K_CRV = 7                       ; CRSR up/down = "-"
K_1   = 56
K_2   = 59
K_3   = 8
K_4   = 11
K_5   = 16
K_6   = 19
K_7   = 24
K_8   = 27
K_COL = 45                      ; :  (left of RETURN)
K_SEM = 50                      ; ;
K_EQU = 53                      ; =
HAT_FHI = $e8                   ; noise frequency of the hats
K_W   = 9
K_A   = 10
K_Z   = 12
K_S   = 13
K_E   = 14
K_LSH = 15
K_R   = 17
K_D   = 18
K_C   = 20
K_F   = 21
K_X   = 23
K_V   = 31
K_J   = 34
K_L   = 42
K_DOT = 44
K_RSH = 52
K_SLASH = 55
K_LARR = 57
K_CTRL = 58
K_SPC = 60
K_CBM = 61
K_Q   = 62
M_SHIFT = $80
M_CBM   = $40

; project block (generated defaults in gen3/project.asm)
PRJ     = $ae00

; ===========================================================================
        * = $0801
        !word basic_next
        !word 2026
        !byte $9e, $32, $30, $36, $31, 0        ; SYS 2061
basic_next
        !word 0
        jmp start               ; SYS 2061
        !fill $0810 - *         ; VIS characters: index 2.. at $0800 + 8 * index
        !source "gen3/vischars.asm"

        !source "sg3/core.asm"
        !source "sg3/seq.asm"
        !source "sg3/ui.asm"
        !source "gen3/params.asm"
        !source "sg3/data.asm"
code_end
        !fill $4000 - *         ; (guard: code must end before the samples)
        !source "gen3/samples.asm"
        !source "gen3/project.asm"
        !source "gen3/visscr.asm"
vis_end
        !fill $c000 - *         ; (guard: must end before the tables)
        !source "gen3/tables.asm"
        !source "sg3/freq.asm"
        !source "sg3/texts.asm"
tables_end
