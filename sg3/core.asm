; ===========================================================================
;  core: start, main loop, sample player (NMI), hardware, MIDI, disk
; ===========================================================================
start
        sei
        cld
        ldx #$ff
        txs
        ldx #2                  ; KERNAL zero page, needed again for disk access
st_zp   lda $00,x
        sta ZPKERN,x
        inx
        bne st_zp
        lda #$35                ; RAM + I/O, no BASIC / KERNAL
        sta $01
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #0
        sta $d01a
        sta $d020
        sta $d021
        lda #$ff
        sta $d019
        lda #$15                ; upper case character set
        sta $d018
        ldx #0                  ; clear the screen
st_cls  lda #$20
        sta SCREEN,x
        sta SCREEN+$100,x
        sta SCREEN+$200,x
        sta SCREEN+$2e8,x
        lda #1
        sta COLRAM,x
        sta COLRAM+$100,x
        sta COLRAM+$200,x
        sta COLRAM+$2e8,x
        inx
        bne st_cls
        jsr set_vectors
        ldx #0                  ; sample player -> zero page
cp_nmi  lda nmi_src,x
        sta NMI_ZP,x
        inx
        cpx #nmi_src_end-nmi_src
        bne cp_nmi
        jsr gen_vol
        jsr gen_sq
        ldx #NP-1               ; globals from the project, sound of pattern 1
st_gl   cpx #NPP
        bcc st_g2
        lda GLOB-NPP,x
        sta par,x
st_g2   dex
        bpl st_gl
        lda #0
        sta play_pat
        sta edit_pat
        jsr sid_init
        jsr snap_load
        jsr set_divs
        jsr mode_setup
        jsr out_rebuild
        jsr out_idle
        jsr set_tempo
        jsr midi_init
        lda $d012
        ora #1
        sta rseed
        lda #$ff                ; keyboard: port A out, port B in
        sta $dc02
        lda #$00
        sta $dc03
        jsr timers_on
        lda #1
        sta page_new
        cli

; ===========================================================================
;  main loop: keys, screen
; ===========================================================================
main
        jsr key_process
        lda need_out
        beq mn1
        lda #0
        sta need_out
        jsr out_rebuild
        lda playing
        bne mn1
        jsr out_idle
mn1
        lda page_new
        beq mn2
        lda #0
        sta page_new
        jsr draw_page
mn2
        lda page                ; VIS: no text at all
        cmp #3
        bne mn2b
        jmp main
mn2b    jsr draw_top_if
        lda page
        beq mn_seq
        cmp #1
        beq mn_par
        jsr perf_update
        jmp mn_msg
mn_seq
        lda grid_dirty          ; pattern changed: all rows, one per loop
        beq mn_s1
        lda #0
        sta grid_dirty
        lda #$0f
        sta trk_dirty
        lda #1
        sta insp_dirty
mn_s1   lda trk_dirty
        beq mn_s2
        jsr low_bit
        eor trk_dirty
        sta trk_dirty
        txa
        jsr draw_row
        jmp mn_msg
mn_s2   lda insp_dirty
        beq mn_s3
        lda #0
        sta insp_dirty
        jsr draw_insp
mn_s3   jsr update_playheads
        jmp mn_msg
mn_par
        lda par_dirty
        beq mn_msg
        lda #0
        sta par_dirty
        jsr draw_params
mn_msg
        jsr msg_update
        jmp main

set_vectors
        lda #<irq
        sta $fffe
        lda #>irq
        sta $ffff
        lda #<nmi_c
        sta $fffa
        lda #0
        sta $fffb
        rts

timers_on                       ; CIA1 timer A = tempo IRQ, CIA2 timer A = samples (NMI)
        lda #%00010001
        sta $dc0e
        lda #$81
        sta $dc0d
        lda #%00010001
        sta $dd0e
        rts

; ===========================================================================
;  Sample player (NMI, 8 kHz) - copied to zero page.
;  Pad plays at 4 kHz: nmi_a advances the pad pointer, nmi_b reads the pad
;  sample (alternating), nmi_c = no pad. All end in the shared amen part.
;  a_adv: "jmp a_slow" (pitched amen) or "bit a_slow" (pitch 0: integer step),
;  one byte, so it is safe to change while the player runs.
;  The NMI is acknowledged first and registers go on the stack: a late NMI
;  (VIC bad line) nests instead of being lost.
; ===========================================================================
nmi_src
        !pseudopc NMI_ZP {
nmi_a
        bit $dd0d
        pha
        txa
        pha
a_swap  lda #<nmi_b
        sta $fffa
        clc
p_frac  lda #$00
p_incf  adc #$00
        sta p_frac+1
        lda p_rd+1
p_inci  adc #$00
        sta p_rd+1
        bcc p_ok
        inc p_rd+2
        lda p_rd+2
p_end   cmp #$ff
        bne p_ok
p_loop  lda #SILENCE_PAGE
        sta p_rd+2
        clc
p_ok                            ; (carry is clear from here on)
a_adv2  !byte $4c, <a_slow, >a_slow      ; copy of a_adv, both are patched
        inc a_rd+1
        bne a_ok
        jmp a_page
nmi_b
        bit $dd0d
        pha
        txa
        pha
b_swap  lda #<nmi_a
        sta $fffa
p_rd    ldx $4000
p_vol   lda $e000,x
        sta mix_p+1
        clc
a_adv   !byte $4c, <a_slow, >a_slow      ; bit / jmp a_slow
        inc a_rd+1
        bne a_ok
a_page  inc a_rd+2
        lda a_rd+2
a_end   cmp #$ff
        bne a_ok
        jmp amen_stop
a_slow  clc
a_frac  lda #$00
a_incf  adc #$00
        sta a_frac+1
        lda a_rd+1
a_inci  adc #$00
        sta a_rd+1
        bcs a_page
a_ok
a_rd    ldx $4000
a_vol   lda $e000,x             ; carry is clear on every path to here
mix_p   adc #$00
        bvc mx_ok
        bpl mx_neg              ; overflow: result negative -> was positive
        lda #$7f
        bne mx_ok
mx_neg  lda #$80
mx_ok   tax
out_slot
        !fill OUT_MAX, $ea
nmi_c
        bit $dd0d
        pha
        txa
        pha
        clc
        jmp a_adv
        }
nmi_src_end

amen_stop                       ; end of slice: stay on the silence page
        lda #SILENCE_PAGE
        sta a_rd+2
        lda #0
        sta a_rd+1
        sta a_incf+1
        sta a_inci+1
        lda #$4c                ; slow path with increment 0: stands still
        sta a_adv
        sta a_adv2
        lda #$ff
        sta a_end+1
        clc
        jmp a_ok

; --- output variants (X = signed mix), copied to out_slot -------------------
out_v_d418                      ; 4 bit through the volume register, voice 3 = DC
        lda OUTTAB,x            ; (filter mode bits are in the table)
        sta $d418
        pla
        tax
        pla
        rti
out_v_pwm                       ; PWM: restart voice 3 oscillator every sample
        lda OUTTAB,x
        sta $d410
        lda #$49
        sta $d412
        lda #$41
        sta $d412
        pla
        tax
        pla
        rti
out_v_end

; ===========================================================================
;  Hardware set-up
; ===========================================================================
sid_init
        ldx #$18
        lda #0
si_l    sta SID,x
        dex
        bpl si_l
        lda #$08
        sta SID+3
        sta SID+10
        lda #$1f
        sta SID+$18
        rts

mode_setup                      ; voice 3 + output variant for the sample mode
        lda #$01                ; NMI off for a moment
        sta $dd0d
        lda #$00
        sta SID+$13
        sta SID+$11
        lda #$f0
        sta SID+$14
        lda #$49                ; pulse + test + gate: constant level
        sta SID+$12
        lda par+P_SMODE
        beq ms_418
        lda #$41                ; PWM: oscillator runs, restarted every sample
        sta SID+$12
        jsr set_rate
        ldx #out_v_end-out_v_pwm-1
ms_cp1  lda out_v_pwm,x
        sta out_slot,x
        dex
        bpl ms_cp1
        jmp ms_on
ms_418
        ldx #out_v_pwm-out_v_d418-1
ms_cp0  lda out_v_d418,x
        sta out_slot,x
        dex
        bpl ms_cp0
ms_on
        lda #$ff                ; filter mode bits: write again
        sta fm_last
        lda $dd0d
        lda playing
        beq ms_out
        lda #$81
        sta $dd0d
ms_out
        rts

; output table: index = signed mix; 418: (v >> 4), PWM: v (pulse width 0..255)
out_rebuild
        ldy par+P_BITS
        lda bits_mask,y
        sta ob_mask
        ldx #0
orb_l   txa
        eor #$80
        and ob_mask
        ldy par+P_SMODE
        bne orb_w
        lsr
        lsr
        lsr
        lsr
        ora fm_bits
orb_w   sta OUTTAB,x
        inx
        bne orb_l
        rts

out_idle                        ; output at rest (NMI off)
        lda #$49
        sta SID+$12
        ldx #$80
        lda OUTTAB,x
        ldy par+P_SMODE
        bne oi_1
        ora fm_bits
        sta $d418
        rts
oi_1    sta $d410
        rts

set_tempo                       ; latch = 2463120 / bpm - 1  (PAL, 24 PPQN)
        lda #$90
        sta dv0
        lda #$95
        sta dv1
        lda #$25
        sta dv2
        lda #0
        ldx #24
stp_l   asl dv0
        rol dv1
        rol dv2
        rol
        bcs stp_s
        cmp par+P_TEMPO
        bcc stp_n
stp_s   sbc par+P_TEMPO
        inc dv0
stp_n   dex
        bne stp_l
        lda dv0
        sec
        sbc #1
        sta $dc04
        lda dv1
        sbc #0
        sta $dc05
        rts

upd_rate                        ; effective rate (crush effect overrides)
        lda fx_bits
        and #FX_CRUSH
        beq ur0
        lda #5
        bne ur1
ur0     lda par+P_RATE
ur1     sta cur_rate
        jsr set_rate
        jmp pad_apply

set_rate
        ldx cur_rate
        lda nmi_lat_lo,x
        sta $dd04
        lda nmi_lat_hi,x
        sta $dd05
        lda par+P_SMODE         ; PWM: voice 3 frequency = 2^20 / period
        beq sr_out
        lda pwm_f_lo,x
        sta SID+$0e
        lda pwm_f_hi,x
        sta SID+$0f
sr_out  rts

; --- gain pages: g 0..8 = g/8 (clean), 9..16 = boost with soft knee --------
gen_vol
        lda #0
        sta gv_g
gv_pg   ldx gv_g
        lda gain_lo,x
        sta gv_inc
        lda gain_hi,x
        sta gv_inc+1
        txa
        clc
        adc #VOLPG
        sta i_ptr+1
        lda #0
        sta i_ptr
        sta gv_acc
        sta gv_acc+1
        sta gv_acc+2
        sta gv_m
gv_m_l  lda gv_acc+1            ; r = acc >> 8, capped at 255
        ldx gv_acc+2
        beq gv_r
        lda #$ff
gv_r    sta gv_r8               ; r capped at 255
        ldx gv_g
        cpx #9
        bcs gv_knee
        cmp #128                ; clean: cap at 127
        bcc gv_o
        lda #127
        bne gv_o
gv_knee cmp #97                 ; boost: linear to 96, then 4:1, cap 127
        bcc gv_o
        sec
        sbc #96
        lsr
        lsr
        clc
        adc #96
        bpl gv_o
        lda #127
gv_o    sta gv_out
        lda gv_m
        cmp #128
        bcs gv_neg
        ora #$80                ; positive half: index 128 + m
        tay
        lda gv_out
        sta (i_ptr),y
gv_neg  lda gv_m                ; negative half: index 128 - m (m >= 1)
        beq gv_nx
        eor #$ff
        sec
        adc #128
        tay
        lda gv_out
        eor #$ff
        clc
        adc #1
        sta (i_ptr),y
gv_nx   clc
        lda gv_acc
        adc gv_inc
        sta gv_acc
        lda gv_acc+1
        adc gv_inc+1
        sta gv_acc+1
        bcc gv_n2
        inc gv_acc+2
gv_n2   inc gv_m
        lda gv_m
        cmp #129
        bne gv_m_l
        inc gv_g
        lda gv_g
        cmp #17
        beq gv_done
        jmp gv_pg
gv_done rts

calc_vol                        ; level pages from ALVL / BOOST / PLVL
        lda par+P_BOOST
        asl
        clc
        adc par+P_ALVL
        cmp #17
        bcc cv1
        lda #16
cv1     tax
        clc
        adc #VOLPG
        sta amen_pg
        lda ghost_of,x
        clc
        adc #VOLPG
        sta ghost_pg
        lda par+P_PLVL
        clc
        adc #VOLPG
        sta pad_pg
        sta p_vol+2
        lda last_ghost          ; the slice that is playing now
        bne cv2
        lda amen_pg
        sta a_vol+2
        rts
cv2     lda ghost_pg
        sta a_vol+2
        rts

; ===========================================================================
;  MIDI clock out (6850 ACIA of the emulated MIDI cartridge)
; ===========================================================================
midi_init
        ldx par+P_MIDI
        beq mi_out
        lda midi_ctl,x
        sta mi_c1+1
        sta mi_c2+1
        lda midi_st,x
        sta ms_st+1
        lda midi_tx,x
        sta ms_tx+1
        lda #$03                ; master reset
mi_c1   sta $de00
        lda midi_cfg,x
mi_c2   sta $de00
mi_out  rts

midi_send                       ; A = byte, dropped if the transmitter is busy
        ldx par+P_MIDI
        beq msd_x
        tax
ms_st   lda $de02
        and #2
        beq msd_x
        txa
ms_tx   sta $de01
msd_x   rts

; ===========================================================================
;  Disk: project save / load through the KERNAL (only when stopped)
; ===========================================================================
disk_op                         ; A = 0 save, 1 load
        sta dk_load
        sei
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        ldx #NPP                ; globals -> project
dk_g    lda par,x
        sta GLOB-NPP,x
        inx
        cpx #NP
        bne dk_g
        lda par+P_PROJ          ; file name "SG3-PROJ-nn"
        ldx #0
dk_d    cmp #10
        bcc dk_d2
        sbc #10
        inx
        bne dk_d
dk_d2   ora #$30
        sta dk_name_end-1
        txa
        ora #$30
        sta dk_name_end-2
        lda par+P_DRIVE
        sta dk_dev
        ldx #2                  ; zero page: ours out, KERNAL's in
dk_z1   lda $00,x
        sta ZPSAVE,x
        lda ZPKERN,x
        sta $00,x
        inx
        bne dk_z1
        lda #$36                ; KERNAL + I/O, BASIC off ($a000-$bfff = RAM)
        sta $01
        lda #1
        sta $cc                 ; no cursor blink
        lda #0
        sta $9d                 ; program mode: no "SEARCHING FOR" messages
        lda #$25                ; KERNAL 60 Hz IRQ
        sta $dc04
        lda #$40
        sta $dc05
        lda #$11
        sta $dc0e
        lda #$81
        sta $dc0d
        cli
        lda dk_load
        bne dk_ld
        lda #dk_name_end-dk_name_save
        ldx #<dk_name_save
        ldy #>dk_name_save
        jsr $ffbd               ; SETNAM
        lda #1
        ldx dk_dev
        ldy #1
        jsr $ffba               ; SETLFS
        lda #<PRJ
        sta $fb
        lda #>PRJ
        sta $fc
        lda #$fb
        ldx #<prj_end
        ldy #>prj_end
        jsr $ffd8               ; SAVE
        jmp dk_res
dk_ld   lda #dk_name_end-dk_name
        ldx #<dk_name
        ldy #>dk_name
        jsr $ffbd
        lda #1
        ldx dk_dev
        ldy #0
        jsr $ffba
        lda #0
        ldx #<PRJ
        ldy #>PRJ
        jsr $ffd5               ; LOAD
dk_res  lda #0
        rol                     ; carry = error
        sta dk_err
        lda $90                 ; status
        and #$bf                ; EOF is fine
        ora dk_err
        sta dk_err
        sei
        lda #$7f
        sta $dc0d
        lda $dc0d
        lda #$35
        sta $01
        ldx #2
dk_z2   lda ZPSAVE,x
        sta $00,x
        inx
        bne dk_z2
        jsr set_vectors
        jsr set_tempo
        lda #$ff
        sta $dc00
        jsr timers_on
        lda dk_err
        bne dk_bad
        lda dk_load
        beq dk_ok
        lda PRJ                 ; loaded: check the header
        cmp #$53
        bne dk_bad
        lda PRJ+2
        cmp #$33
        bne dk_bad
        lda PRJ+3               ; version 1: cutoff was the plain high byte
        cmp #2
        bcs dk_v2
        ldx #15
dk_cv   ldy #0
dk_cs   lda cut_hi,y            ; smallest new CUT that is at least as open
        cmp SNAP+P_CUT*16,x
        bcs dk_cf
        iny
        bne dk_cs
        dey
dk_cf   tya
        sta SNAP+P_CUT*16,x
        dex
        bpl dk_cv
dk_v2   lda PRJ+3               ; before version 3: no track lengths
        cmp #3
        bcs dk_v3
        ldx #63
        lda #16
dk_ln   sta P_LEN,x
        dex
        bpl dk_ln
        lda #3
        sta PRJ+3
dk_v3
        ldx #NPP
dk_g2   lda GLOB-NPP,x
        sta par,x
        inx
        cpx #NP
        bne dk_g2
        lda #0
        sta play_pat
        sta edit_pat
        jsr snap_load
        jsr set_divs
        jsr mode_setup
        jsr set_tempo
        jsr midi_init
        lda #1
        sta need_out
        lda #<msg_loaded
        ldx #>msg_loaded
        jmp dk_msg
dk_ok   lda #<msg_saved
        ldx #>msg_saved
        jmp dk_msg
dk_bad  lda #<msg_diskerr
        ldx #>msg_diskerr
dk_msg  jsr show_msg
        lda #1
        sta page_new
        sta top_dirty
        cli
        rts

dk_name_save
        !byte $40, $30, $3a     ; "@0:" = replace
dk_name
        !byte $53, $47, $33, $2d, $50, $52, $4f, $4a, $2d, $30, $31    ; SG3-PROJ-01
dk_name_end
