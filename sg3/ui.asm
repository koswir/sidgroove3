; ===========================================================================
;  UI (main loop side): keys, editing, pages, drawing
; ===========================================================================
e_ptr   = $0e                   ; editing pointer (low byte usually 0)

; --- keys ------------------------------------------------------------------------
key_process
        ldx kq_r
        cpx kq_w
        bne kp_1
        rts
kp_1    lda kq_buf,x
        sta key
        inx
        txa
        and #7
        sta kq_r
        lda dk_pend             ; waiting for RETURN to confirm disk access?
        beq kp_2
        ldx #0
        stx dk_pend
        ldx key
        cpx #K_RET
        bne kp_can
        sec
        sbc #1
        jmp disk_op
kp_can  lda #<msg_cancel
        ldx #>msg_cancel
        jmp show_msg
kp_2    lda #<kt_glob
        ldx #>kt_glob
        jsr dispatch
        bcc kp_out
        ldx page
        lda kt_page_lo,x
        pha
        lda kt_page_hi,x
        tax
        pla
        jsr dispatch
kp_out  rts

dispatch                        ; table A/X: (code, handler lo, hi)..., $ff
        sta m_str               ; C = 1: key not in the table
        stx m_str+1
        ldy #0
dp_l    lda (m_str),y
        cmp #$ff
        beq dp_no
        cmp key
        beq dp_hit
        iny
        iny
        iny
        bne dp_l
dp_no   sec
        rts
dp_hit  iny
        lda (m_str),y
        sta dp_j+1
        iny
        lda (m_str),y
        sta dp_j+2
        jsr dp_j
        clc
        rts
dp_j    jmp $ffff

; --- global keys -------------------------------------------------------------
kg_play lda playing
        beq kgp_s
        jmp play_stop
kgp_s   jmp play_start
kg_seq  lda #0
        beq set_page
kg_par  lda #1
        bne set_page
kg_perf lda #2
        bne set_page
kg_vis  lda #3
set_page
        pha
        lda vis_on              ; leaving VIS: normal text mode again
        beq sp_1
        jsr vis_leave
sp_1    pla
        sta page
        lda #1
        sta page_new
        rts
kg_m0   ldx #0
        beq mute_tog
kg_m1   ldx #1
        bne mute_tog
kg_m2   ldx #2
        bne mute_tog
kg_m3   ldx #3
mute_tog
        lda bitmask,x
        sei
        eor par+P_MUTE
        sta par+P_MUTE
        ldx #P_MUTE
        jsr par_apply
        lda #1
        sta snd_dirty
        sta top_dirty
        cli
        rts

kg_snap                         ; C= S: sound + mutes -> edit pattern
        lda #<SNAP
        sta e_ptr
        lda #>SNAP
        sta e_ptr+1
        ldx #0
ksn_l   ldy edit_pat
        lda par,x
        sta (e_ptr),y
        lda e_ptr
        clc
        adc #16
        sta e_ptr
        bcc ksn_n
        inc e_ptr+1
ksn_n   inx
        cpx #NPP
        bne ksn_l
        lda #0
        sta snd_dirty
        lda #1
        sta top_dirty
        lda #<msg_snap
        ldx #>msg_snap
        jmp show_msg


kg_dsave
        lda #1
        bne kgd
kg_dload
        lda #2
kgd     ldx page                ; not from the VIS page (no text there)
        cpx #3
        beq kgd_v
        ldx playing
        bne kgd_no
        sta dk_pend
        cmp #1
        bne kgd_l
        lda #<msg_dsave_q
        ldx #>msg_dsave_q
        jmp show_msg
kgd_l   lda #<msg_dload_q
        ldx #>msg_dload_q
        jmp show_msg
kgd_v   rts
kgd_no  lda #<msg_stopfirst
        ldx #>msg_stopfirst
        jmp show_msg

; --- play / stop -----------------------------------------------------------------
play_start
        sei
        lda #$fa                ; MIDI start
        jsr midi_send
        lda #9                  ; first ticks: bar change, then step 1
        sta tick
        lda #$ff
        sta gstep
        ldx #3
ps0     sta ts,x
        dex
        bpl ps0
        lda #0
        ldx #11
ps1     sta ev_c,x
        dex
        bpl ps1
        ldx #3
ps2     sta echo_c,x
        sta lfo_ph_lo,x
        sta lfo_ph_hi,x
        dex
        bpl ps2
        sta mode_scene
        sta has_amen
        lda edit_pat            ; pattern mode: the sound is not reloaded
        sta play_pat
        jsr set_divs
        lda #1
        sta playing
        sta top_dirty
        sta grid_dirty
        lda #$ff
        sta scn_dirty
        lda #$0f
        sta mg_dirty
        lda $dd0d
        lda #$81                ; samples on
        sta $dd0d
        cli
        rts

play_stop
        sei
        lda #0
        sta playing
        sta mode_scene
        lda #$7f                ; samples off
        sta $dd0d
        lda #$fc                ; MIDI stop
        jsr midi_send
        lda #0
        sta ap_on
        jsr amen_silence
        lda #0
        sta pad_on
        jsr pad_apply
        lda b_wave
        sta SID+4
        lda s_wave
        sta SID+11
        lda #0
        sta b_gate
        sta b_gcnt
        sta b_gcnt+1
        sta s_gcnt
        sta b_gliding
        sta b_slide
        ldx #11
pst1    sta ev_c,x
        dex
        bpl pst1
        ldx #3
pst2    sta echo_c,x
        sta act,x
        dex
        bpl pst2
        lda #$ff
        sta q_scene
        jsr out_idle
        lda #1
        sta top_dirty
        sta grid_dirty
        lda #$ff
        sta scn_dirty
        lda #$0f
        sta mg_dirty
        cli
        rts

; ===========================================================================
;  SEQ page
; ===========================================================================
sq_up   lda cur_t
        beq sq_o
        jsr mv_save
        dec cur_t
        jmp mv_done
sq_dn   lda cur_t
        cmp #3
        beq sq_o
        jsr mv_save
        inc cur_t
        jmp mv_done
sq_lf   jsr mv_save
        lda cur_s
        sec
        sbc #1
        and #15
        sta cur_s
        jmp mv_done
sq_rt   jsr mv_save
        lda cur_s
        clc
        adc #1
        and #15
        sta cur_s
        jmp mv_done
mv_save lda cur_t
        sta old_t
        lda cur_s
        sta old_s
sq_o    rts
mv_done jsr fld_fix
        lda old_t
        ldx old_s
        jsr draw_cell
        lda cur_t
        ldx cur_s
        jsr draw_cell
        jmp draw_insp

fld_fix                         ; field index valid for this track?
        lda cur_t
        asl
        asl
        ora cur_f
        tax
        lda fld_tab,x
        bpl ff_ok
        lda #0
        sta cur_f
ff_ok   rts

get_ft  lda cur_t
        asl
        asl
        ora cur_f
        tax
        lda fld_tab,x
        sta cur_ft
        rts

sq_fld  inc cur_f
        lda cur_f
        cmp #4
        bcc sf_1
        lda #0
        sta cur_f
sf_1    jsr fld_fix
        jmp draw_insp

sq_fldp dec cur_f               ; R: previous field
        bpl sfp_1
        lda #3
        sta cur_f
sfp_1   lda cur_t
        asl
        asl
        ora cur_f
        tax
        lda fld_tab,x           ; tracks with 3 fields: skip the empty 4th
        bpl sf_1
        dec cur_f
        jmp sf_1

ed_main ldx cur_t               ; e_ptr -> main array, Y = index, X = track
        lda trk_main_hi,x
ed_pg   sta e_ptr+1
        lda #0
        sta e_ptr
        lda edit_pat
        asl
        asl
        asl
        asl
        ora cur_s
        tay
        ldx cur_t
        rts
ed_fx   ldx cur_t
        lda trk_fx_hi,x
        jmp ed_pg

ed_redraw
        lda cur_t
        jsr draw_row
        jmp draw_insp

sq_tog  jsr ed_main             ; SPACE: step on / off
        lda (e_ptr),y
        cmp trk_empty,x
        beq st_ins
        cpx #1
        bne st_rem
        cmp #$ff                ; pad STOP is not remembered
        beq st_clr
st_rem  sta ed_last,x
st_clr  lda trk_empty,x
        sta (e_ptr),y
        jmp ed_redraw
st_ins  lda ed_last,x
        sta (e_ptr),y
        jmp ed_redraw

sq_del  jsr ed_main             ; DEL: clear step and its flags
        lda trk_empty,x
        sta (e_ptr),y
        jsr ed_fx
        lda #0
        sta (e_ptr),y
        jmp ed_redraw

sq_inc  lda #1
        bne ed_change
sq_dec  lda #$ff
        bne ed_change
sq_incb jsr get_ft
        ldx cur_ft
        lda ft_big,x
        bne ed_change
sq_decb jsr get_ft
        ldx cur_ft
        lda ft_big,x
        eor #$ff
        clc
        adc #1
ed_change                       ; A = signed delta for the selected field
        sta ed_d
        jsr get_ft
        jsr ed_main
        lda (e_ptr),y
        cmp trk_empty,x
        bne ec_has
        ldx cur_ft              ; empty step: + / - on the main field inserts
        lda ft_kind,x
        bne ec_out
        ldx cur_t
        lda ed_last,x
        sta (e_ptr),y
        jmp ed_redraw
ec_has  lda cur_ft              ; note field (type 5) of a hat?
        cmp #5
        bne ec_h2
        lda (e_ptr),y           ; note field of a hat: short / mid / long
        bpl ec_h2
        and #3
        clc
        adc ed_d
        bmi ec_h0
        cmp #3
        bcc ec_h1
        lda #2
        bne ec_h1
ec_h0   lda #0
ec_h1   ora #$80
        sta (e_ptr),y
        jmp ed_redraw
ec_h2   jsr ed_get
        clc
        adc ed_d
        sta ed_v
        ldx cur_ft
        lda ed_v
        bmi ec_min
        cmp ft_min,x
        bcc ec_min
        cmp ft_max,x
        bcc ec_ok
        beq ec_ok
        lda ft_max,x
        jmp ec_ok
ec_min  lda ft_min,x
ec_ok   jsr ed_set
        lda ed_k
        bne ec_rd
        ldx cur_t
        lda ed_v
        sta ed_last,x
ec_rd   jmp ed_redraw
ec_out  rts

ed_ptrk                         ; e_ptr / Y for the field cur_ft
        ldx cur_ft
        lda ft_kind,x
        sta ed_k
        ldx cur_t
        lda ed_k
        beq ek_main
        cmp #1
        beq ek_pt
        cmp #4
        beq ek_len
        lda trk_fx_hi,x
        jmp ed_pg
ek_main lda trk_main_hi,x
        jmp ed_pg
ek_pt   lda trk_pt_hi,x
        jmp ed_pg
ek_len  lda #>BS_LN
        jmp ed_pg

ed_get  jsr ed_ptrk             ; -> A = field value
        lda (e_ptr),y
        ldx ed_k
        cpx #2
        bne eg_3
        lsr                     ; probability: 3 = 100% ... 0 = 25%
        lsr
        and #3
        eor #3
        rts
eg_3    cpx #3
        bne eg_out
        lsr                     ; ratchet
        lsr
        lsr
        lsr
        and #3
eg_out  rts

ed_set  sta ed_v                ; after ed_get: e_ptr / Y / ed_k are set
        ldx ed_k
        cpx #2
        bne es_3
        eor #3
        asl
        asl
        sta ed_t
        lda (e_ptr),y
        and #$f3
        ora ed_t
        sta (e_ptr),y
        rts
es_3    cpx #3
        bne es_raw
        asl
        asl
        asl
        asl
        sta ed_t
        lda (e_ptr),y
        and #$cf
        ora ed_t
        sta (e_ptr),y
        rts
es_raw  sta (e_ptr),y
        rts

sq_dot  ldx cur_t               ; ghost (amen) / accent (bass, synth)
        cpx #1
        beq sd_out
        jsr ed_main
        lda (e_ptr),y
        cmp trk_empty,x
        beq sd_out
        jsr ed_fx
        lda (e_ptr),y
        eor #1
        sta (e_ptr),y
        jmp ed_redraw
sd_out  rts

sq_sl   ldx cur_t               ; slide (bass) / STOP (pad)
        cpx #2
        beq ssl_b
        cpx #1
        bne sd_out
        jsr ed_main
        lda (e_ptr),y
        cmp #$ff
        beq ssl_e
        lda #$ff
        bne ssl_s
ssl_e   lda #0
ssl_s   sta (e_ptr),y
        jmp ed_redraw
ssl_b   jsr ed_main
        lda (e_ptr),y
        cmp #$ff
        beq sd_out
        jsr ed_fx
        lda (e_ptr),y
        eor #2
        sta (e_ptr),y
        jmp ed_redraw

sq_d1   lda #1
        bne set_div
sq_d2   lda #2
        bne set_div
sq_d4   lda #4
        bne set_div
sq_d8   lda #8
sq_hat0 lda #$80                ; : ; =  hat short / mid / long on bass or synth
        bne sq_hat
sq_hat1 lda #$81
        bne sq_hat
sq_hat2 lda #$82
sq_hat  sta ed_v
        ldx cur_t
        cpx #2
        bcs sh_ok
        lda #<msg_hatonly
        ldx #>msg_hatonly
        jmp show_msg
sh_ok   jsr ed_main
        lda ed_v
        sta (e_ptr),y
        sta ed_last,x
        jmp ed_redraw

sq_lsh  lda #$ff                ; C= 5 / C= 6: track length - / +
        bne sq_lch
sq_llg  lda #1
sq_lch  sta ed_t
        lda cur_t
        asl
        asl
        asl
        asl
        ora edit_pat
        tay
        lda P_LEN,y
        clc
        adc ed_t
        beq sql_o               ; 1..16
        cmp #17
        bcs sql_o
        sta P_LEN,y
        ldx edit_pat            ; playing: at once
        cpx play_pat
        bne sql_r
        ldx cur_t
        sta cur_len,x
sql_r   lda #$0f                ; the perform mini grids too
        sta mg_dirty
        jmp ed_redraw
sql_o   rts

set_div                         ; divider of the track in the edit pattern
        sta ed_t                ; (the sequencer takes it at the next bar)
        lda cur_t
        asl
        asl
        asl
        asl
        ora edit_pat
        tay
        lda ed_t
        sta P_DIV,y
        jmp ed_redraw

sq_pprev                        ; no wrap: 1 and 16 are the ends
        lda edit_pat
        beq sqp_o
        sec
        sbc #1
        jmp sq_pset
sq_pnext
        lda edit_pat
        cmp #15
        bcs sqp_o
        adc #1
sq_pset sta edit_pat
        lda playing
        bne sqp_1
        lda edit_pat
        sta play_pat
sqp_1   lda #1
        sta grid_dirty
        sta top_dirty
        lda #$0f
        sta mg_dirty
sqp_o   rts

sq_copy lda cur_t
        sta clip_t
        ldx #0
        jmp trk_xfer
sq_paste
        lda clip_t
        bmi sqv_1               ; nothing copied: trk_xfer says so
        cmp cur_t
        beq sqv_1
        cmp #2                  ; bass <-> synth is fine
        bcc sqv_o
        lda cur_t
        cmp #2
        bcs sqv_1
sqv_o   lda #<msg_othertrk
        ldx #>msg_othertrk
        jmp show_msg
sqv_1   ldx #1

trk_xfer                        ; X = 0 copy / 1 paste: track cur_t of edit_pat
        stx tx_dir
        txa
        bne tx_0
        ldx #15                 ; note lengths 1 unless the track has them
        lda #1                  ; (synth -> bass)
tx_f    sta CLIP_T+48,x
        dex
        bpl tx_f
tx_0    lda #0
        sta tx_k
tx_kl   lda tx_k
        asl
        asl
        ora cur_t
        tax
        lda trk_main_hi,x       ; main, pitch, flags, length pages
        beq tx_next
        sta e_ptr+1
        lda #0
        sta e_ptr
        lda tx_k
        asl
        asl
        asl
        asl
        tax
        lda edit_pat
        asl
        asl
        asl
        asl
        tay
        lda #16
        sta tx_n
tx_l    lda tx_dir
        bne tx_p
        lda (e_ptr),y
        sta CLIP_T,x
        jmp tx_c
tx_p    lda CLIP_T,x
        sta (e_ptr),y
tx_c    inx
        iny
        dec tx_n
        bne tx_l
tx_next inc tx_k
        lda tx_k
        cmp #4
        bne tx_kl
        lda cur_t
        asl
        asl
        asl
        asl
        ora edit_pat
        tay
        lda tx_dir
        bne tx_dp
        lda P_DIV,y
        sta CLIP_T+64
        lda P_LEN,y
        sta CLIP_T+65
        lda #<msg_copied
        ldx #>msg_copied
        jmp show_msg
tx_dp   lda clip_t
        bmi tx_none
        lda CLIP_T+64
        sta P_DIV,y
        lda CLIP_T+65
        sta P_LEN,y
        jsr ed_redraw
        lda #<msg_pasted
        ldx #>msg_pasted
        jmp show_msg
tx_none lda #<msg_noclip
        ldx #>msg_noclip
        jmp show_msg

; ===========================================================================
;  PARAMS page
; ===========================================================================
pg_at   ldx pcol                ; A = parameter at (pcol, prow), $ff = none
        lda pcol_base,x
        clc
        adc prow
        tax
        lda par_grid,x
        rts

pr_up   lda #$ff
        bne pr_vert
pr_dn   lda #1
pr_vert sta pr_d
        lda prow
        sta pr_sv
pv_l    lda prow
        clc
        adc pr_d
        cmp #PROWS
        bcs pv_no
        sta prow
        jsr pg_at
        cmp #$ff
        beq pv_l
        jmp pr_sel
pv_no   lda pr_sv
        sta prow
        rts
pr_lf   lda pcol
        beq pr_rts
        dec pcol
        jmp pr_horz
pr_rt   lda pcol
        cmp #3
        beq pr_rts
        inc pcol
pr_horz jsr pg_at
        cmp #$ff
        bne pr_sel
        lda prow
        sta pr_sv
ph_up   dec prow
        bmi ph_dn0
        jsr pg_at
        cmp #$ff
        bne pr_sel
        jmp ph_up
ph_dn0  lda pr_sv
        sta prow
ph_dn   inc prow
        lda prow
        cmp #PROWS
        bcs ph_no
        jsr pg_at
        cmp #$ff
        bne pr_sel
        jmp ph_dn
ph_no   lda pr_sv
        sta prow
pr_rts  rts
pr_sel  lda par_sel
        sta pr_old
        jsr pg_at
        sta par_sel
        ldx pr_old
        jsr draw_pcell
        ldx par_sel
        jmp draw_pcell

pr_inc  lda #1
        bne pr_add
pr_dec  lda #$ff
        bne pr_add
pr_incb ldx par_sel
        lda par_big,x
        bne pr_add
pr_decb ldx par_sel
        lda par_big,x
        eor #$ff
        clc
        adc #1
pr_add  ldx par_sel
        sei
        jsr par_add
        cli
        rts

pr_joyud
        ldx #P_JOYUD
        bne pr_joy
pr_joylr
        ldx #P_JOYLR
pr_joy  lda par_sel
        cmp #P_MUTE
        bcs pj_no
        sta par,x
        lda #1
        sta par_dirty
        lda #<msg_joyset
        ldx #>msg_joyset
        jmp show_msg
pj_no   lda #<msg_joyonly
        ldx #>msg_joyonly
        jmp show_msg

; ===========================================================================
;  PERFORM page
; ===========================================================================
pf_s0   lda #0
        beq scene_go
pf_s1   lda #1
        bne scene_go
pf_s2   lda #2
        bne scene_go
pf_s3   lda #3
        bne scene_go
pf_s4   lda #4
        bne scene_go
pf_s5   lda #5
        bne scene_go
pf_s6   lda #6
        bne scene_go
pf_s7   lda #7
        bne scene_go
pf_go   lda pc_sc
scene_go                        ; queue scene A (starts at the next bar)
        sta sg_s
        asl
        asl
        asl
        asl
        tax
        lda SCENES,x
        cmp #$ff
        bne sg_ok
        lda #<msg_empty
        ldx #>msg_empty
        jmp show_msg
sg_ok   lda sg_s
        sta q_scene
        lda #1
        sta top_dirty
        lda #$ff
        sta scn_dirty
        lda playing
        bne sg_out
        jmp play_start
sg_out  rts

pf_up   lda pc_sc
        beq pf_o
        jsr scn_mark
        dec pc_sc
        jmp pf_d
pf_dn   lda pc_sc
        cmp #7
        beq pf_o
        jsr scn_mark
        inc pc_sc
        jmp pf_d
pf_lf   lda pc_sl
        sec
        sbc #1
        and #15
        sta pc_sl
        jmp pf_d
pf_rt   lda pc_sl
        clc
        adc #1
        and #15
        sta pc_sl
pf_d    lda pc_sc
        jmp scn_mark
pf_o    rts

pf_inc  lda #1
        bne pf_chg
pf_dec  lda #$ff
        bne pf_chg
pf_incb lda #4
        bne pf_chg
pf_decb lda #$fc
pf_chg  sta ed_d                ; pattern number in the chain slot
        lda pc_sc
        asl
        asl
        asl
        asl
        ora pc_sl
        tax
        lda SCENES,x
        cmp #$ff
        bne pc_h
        lda pc_sl               ; empty slot: copy of the slot before it
        beq pc_e                ; (first slot: the edit pattern)
        lda SCENES-1,x
        bpl pc_st               ; (before it empty too: the edit pattern)
pc_e    lda edit_pat
        jmp pc_st
pc_h    clc
        adc ed_d
        bmi pc_0
        cmp #16
        bcc pc_st
        lda #15
        bne pc_st
pc_0    lda #0
pc_st   sta SCENES,x
        jmp pf_d

pf_end  lda pc_sc               ; SPACE: chain ends here
        asl
        asl
        asl
        asl
        ora pc_sl
        tax
        lda #$ff
        sta SCENES,x
        jmp pf_d

pf_copy ldx #0
        jsr pat_xfer
        lda #1
        sta clip_p
        lda #<msg_pcopied
        ldx #>msg_pcopied
        jmp show_msg
pf_paste
        lda clip_p
        bne pfp_1
        lda #<msg_noclip
        ldx #>msg_noclip
        jmp show_msg
pfp_1   ldx #1
        jsr pat_xfer
        lda #1
        sta grid_dirty
        lda #$0f
        sta mg_dirty
        lda #<msg_ppasted
        ldx #>msg_ppasted
        jmp show_msg

pat_xfer                        ; X = 0 copy / 1 paste: whole edit pattern
        stx tx_dir
        lda edit_pat
        asl
        asl
        asl
        asl
        sta tx_base
        ldx #0
        stx e_ptr
        lda #>AM_SL
        sta e_ptr+1
px_pg   ldy tx_base             ; 11 step arrays
        lda #16
        sta tx_n
px_l    jsr px_byte
        iny
        dec tx_n
        bne px_l
        inc e_ptr+1
        lda e_ptr+1
        cmp #>SY_FX+1
        bne px_pg
        lda #<SNAP              ; sound snapshot + dividers: [row*16 + pattern]
        sta e_ptr
        lda #>SNAP
        sta e_ptr+1
        lda #NPP+4
        sta tx_n
px_s    ldy edit_pat
        jsr px_byte
        lda e_ptr
        clc
        adc #16
        sta e_ptr
        bcc px_s2
        inc e_ptr+1
px_s2   dec tx_n
        bne px_s
        lda #<P_LEN             ; track lengths: [track*16 + pattern]
        sta e_ptr
        lda #>P_LEN
        sta e_ptr+1
        lda #4
        sta tx_n
px_ln   ldy edit_pat
        jsr px_byte
        lda e_ptr
        clc
        adc #16
        sta e_ptr
        bcc px_l2
        inc e_ptr+1
px_l2   dec tx_n
        bne px_ln
        rts
px_byte lda tx_dir
        bne pxb_p
        lda (e_ptr),y
        sta CLIP_P,x
        inx
        rts
pxb_p   lda CLIP_P,x
        sta (e_ptr),y
        inx
        rts

; ===========================================================================
;  Drawing helpers
; ===========================================================================
set_row                         ; X = row -> m_ptr (screen), m_ptr2 (colour)
        lda scr_lo,x
        sta m_ptr
        sta m_ptr2
        lda scr_hi,x
        sta m_ptr+1
        clc
        adc #>(COLRAM-SCREEN)
        sta m_ptr2+1
        rts

put_char                        ; A at column Y, colour txt_col; Y++
        sta (m_ptr),y
        lda txt_col
        sta (m_ptr2),y
        iny
        rts

put_sp  lda #$20
        jsr put_char
        dex
        bne put_sp
        rts

put_to40                        ; spaces up to the end of the row
        cpy #40
        bcs pt_out
        lda #$20
        jsr put_char
        jmp put_to40
pt_out  rts

put_inl                         ; jsr put_inl / !scr "text", 0
        pla
        sta m_str
        pla
        sta m_str+1
        sty pi_y
pi_l    inc m_str
        bne pi_1
        inc m_str+1
pi_1    ldy #0
        lda (m_str),y
        beq pi_e
        ldy pi_y
        jsr put_char
        sty pi_y
        jmp pi_l
pi_e    lda m_str+1
        pha
        lda m_str
        pha
        ldy pi_y
        rts

put_dec2                        ; A = 0..99, two digits
        ldx #0
pd2_l   cmp #10
        bcc pd2_o
        sbc #10
        inx
        bne pd2_l
pd2_o   pha
        txa
        ora #$30
        jsr put_char
        pla
        ora #$30
        jmp put_char

put_dec3                        ; A = 0..255, three columns, leading spaces
        ldx #0
pd3_h   cmp #100
        bcc pd3_1
        sbc #100
        inx
        bne pd3_h
pd3_1   sta pd_v
        stx pd_h
        txa
        beq pd3_sp
        ora #$30
        bne pd3_c
pd3_sp  lda #$20
pd3_c   jsr put_char
        lda pd_v
        ldx #0
pd3_t   cmp #10
        bcc pd3_2
        sbc #10
        inx
        bne pd3_t
pd3_2   sta pd_v
        txa
        bne pd3_td
        lda pd_h
        beq pd3_sp2
        lda #0
pd3_td  ora #$30
        bne pd3_c2
pd3_sp2 lda #$20
pd3_c2  jsr put_char
        lda pd_v
        ora #$30
        jmp put_char

put_block                       ; A/X: (row, column, colour, "text", 0)..., $ff
        sta m_str
        stx m_str+1
pb_l    ldy #0
        lda (m_str),y
        cmp #$ff
        beq pb_out
        tax
        jsr set_row
        ldy #1
        lda (m_str),y
        sta pb_col
        iny
        lda (m_str),y
        sta txt_col
        lda m_str
        clc
        adc #3
        sta m_str
        bcc pb_s
        inc m_str+1
pb_s    ldy #0
        lda (m_str),y
        beq pb_end
        ldy pb_col
        jsr put_char
        sty pb_col
        inc m_str
        bne pb_s
        inc m_str+1
        jmp pb_s
pb_end  inc m_str
        bne pb_l
        inc m_str+1
        jmp pb_l
pb_out  rts

; --- VIS page ------------------------------------------------------------------
vis_enter                       ; outlines from vis_rle, ECM on
        lda #0
        sta vis_on
        sta $d021
        sta $d022
        sta $d023
        sta $d024
        ldx #0
ve_f    lda #VIS_EMPTY
        sta SCREEN,x
        sta SCREEN+$100,x
        sta SCREEN+$200,x
        sta SCREEN+$2e8,x
        lda #0                  ; char pixels = black, the rest = shape colour
        sta COLRAM,x
        sta COLRAM+$100,x
        sta COLRAM+$200,x
        sta COLRAM+$2e8,x
        inx
        bne ve_f
        lda #<SCREEN
        sta m_ptr
        lda #>SCREEN
        sta m_ptr+1
        lda #<vis_rle
        sta m_str
        lda #>vis_rle
        sta m_str+1
ve_l    ldy #0
        lda (m_str),y           ; empty cells before the next code
        cmp #$ff
        beq ve_end
        clc
        adc m_ptr
        sta m_ptr
        bcc ve_1
        inc m_ptr+1
ve_1    iny
        lda (m_str),y
        dey
        sta (m_ptr),y
        inc m_ptr
        bne ve_2
        inc m_ptr+1
ve_2    lda m_str
        clc
        adc #2
        sta m_str
        bcc ve_l
        inc m_str+1
        jmp ve_l
ve_end  lda #$12                ; screen $0400, characters $0800
        sta $d018
        lda $d011
        ora #$40                ; extended colour mode
        sta $d011
        lda #1
        sta vis_on
        rts

vis_leave
        lda #0
        sta vis_on
        lda $d011
        and #$bf
        sta $d011
        lda #$15
        sta $d018
        lda #0
        sta $d021
        ldx #24                 ; the bottom row is not part of the body
        jsr set_row
        ldy #39
        lda #$20
vl_c    sta (m_ptr),y
        dey
        bpl vl_c
        rts

clr_body                        ; rows 1..23
        ldx #1
cb_l    jsr set_row
        ldy #39
        lda #$20
cb_c    sta (m_ptr),y
        dey
        bpl cb_c
        inx
        cpx #24
        bne cb_l
        rts

show_msg                        ; A/X = text (0 terminated) on the bottom row
        ldy page                ; (none on the VIS page)
        cpy #3
        bne sm_0
        rts
sm_0    sta m_str
        stx m_str+1
        ldx #MSG_ROW
        jsr set_row
        lda #1
        sta txt_col
        ldy #0
sm_l    lda (m_str),y
        beq sm_e
        jsr put_char
        jmp sm_l
sm_e    jsr put_to40
        lda #150
        sta msg_t
        lda ui_tick
        sta msg_lt
        rts

msg_update
        lda msg_t
        beq mu_out
        lda ui_tick
        cmp msg_lt
        beq mu_out
        sta msg_lt
        dec msg_t
        bne mu_out
        ldx #MSG_ROW
        jsr set_row
        ldy #0
        jmp put_to40
mu_out  rts

; ===========================================================================
;  Pages
; ===========================================================================
draw_page
        lda page
        cmp #3
        bne dp_txt
        jmp vis_enter
dp_txt  jsr clr_body
        lda #1
        sta top_dirty
        lda page
        bne dpg_1
        lda #<txt_seq
        ldx #>txt_seq
        jsr put_block
        jsr draw_ruler
        lda #1
        sta grid_dirty
        rts
dpg_1   cmp #1
        bne dpg_2
        lda #<txt_par
        ldx #>txt_par
        jsr put_block
        ldx #0
dpg_pl  lda par,x
        sta par_shown,x
        stx dpa_x
        jsr draw_pcell
        ldx dpa_x
        inx
        cpx #NP
        bne dpg_pl
        lda #0
        sta par_dirty
        rts
dpg_2   lda #<txt_perf
        ldx #>txt_perf
        jsr put_block
        jmp perf_reset

draw_top_if
        lda top_dirty
        bne draw_top
        rts
draw_top
        lda #0
        sta top_dirty
        ldx #0
        jsr set_row
        ldy #0
        lda #3
        sta txt_col
        jsr put_inl
        !scr "sidgroove3 ", 0
        lda #1
        sta txt_col
        lda page                ; page name
        asl
        adc page
        tax
        lda page_nm,x
        jsr put_char
        lda page_nm+1,x
        jsr put_char
        lda page_nm+2,x
        jsr put_char
        lda #15
        sta txt_col
        jsr put_inl
        !scr " ed", 0
        lda #1
        sta txt_col
        lda edit_pat
        clc
        adc #1
        jsr put_dec2
        lda #15
        sta txt_col
        jsr put_inl
        !scr " pl", 0
        lda #1
        sta txt_col
        lda play_pat
        clc
        adc #1
        jsr put_dec2
        lda #$20
        jsr put_char
        lda #7                  ; scene: playing > queued
        sta txt_col
        lda #$2d
        ldx mode_scene
        beq dt_s1
        ldx playing
        beq dt_s1
        lda cur_scene
        clc
        adc #1
dt_s1   jsr put_char
        lda #$20
        ldx q_scene
        bmi dt_s2
        lda #$3e
        jsr put_char
        lda q_scene
        clc
        adc #1
dt_s2   jsr put_char
        lda #$20
        jsr put_char
        lda #1
        sta txt_col
        lda par+P_TEMPO
        jsr put_dec3
        lda #$20
        jsr put_char
        ldx #0                  ; tracks: letter = on, - = muted
dt_m    lda trk_col,x
        sta txt_col
        lda par+P_MUTE
        and bitmask,x
        beq dt_m1
        lda #11
        sta txt_col
        lda #$2d
        bne dt_m2
dt_m1   lda trk_letter,x
dt_m2   jsr put_char
        inx
        cpx #4
        bne dt_m
        lda #$20
        jsr put_char
        lda #1
        sta txt_col
        lda #$2e                ; play state
        ldx playing
        beq dt_p
        lda #$3e
dt_p    jsr put_char
        lda #$20
        ldx snd_dirty
        beq dt_d
        lda #$2a                ; "*" = sound changed, not saved in the pattern
dt_d    jsr put_char
        jmp put_to40

; --- SEQ ---------------------------------------------------------------------------
draw_ruler
        ldx #GRID_ROW-1
        jsr set_row
        lda #11
        sta txt_col
        ldy #GRID_COL
        ldx #0
dr_l    txa
        and #3
        bne dr_dot
        txa
        lsr
        lsr
        clc
        adc #$31
        bne dr_c
dr_dot  lda #$2e
dr_c    jsr put_char
        lda #$20
        jsr put_char
        inx
        cpx #16
        bne dr_l
        rts

draw_grid
        lda #0
dg_l    sta dg_t
        jsr draw_row
        lda dg_t
        clc
        adc #1
        cmp #4
        bne dg_l
        rts

draw_row                        ; A = track
        sta dr_t
        clc
        adc #GRID_ROW
        tax
        jsr set_row
        ldx dr_t
        lda trk_col,x
        sta txt_col
        txa                     ; "am/1 16 ": track, divider, length
        asl
        tax
        ldy #0
        lda trk_short,x
        jsr put_char
        lda trk_short+1,x
        jsr put_char
        lda #12
        sta txt_col
        lda #$2f
        jsr put_char
        lda dr_t
        asl
        asl
        asl
        asl
        ora edit_pat
        sta dr_i
        tax
        lda P_DIV,x
        ora #$30
        jsr put_char
        lda #$20
        jsr put_char
        ldx dr_i
        lda P_LEN,x
        jsr put_dec2
        lda #$20
        jsr put_char
        lda #0
        sta dr_s
drw_c   lda dr_t
        ldx dr_s
        jsr draw_cell
        inc dr_s
        lda dr_s
        cmp #16
        bne drw_c
        rts

draw_cell                       ; A = track, X = step (edit pattern)
        sta dc_t
        stx dc_s
        clc
        adc #GRID_ROW
        tax
        jsr set_row
        lda edit_pat
        asl
        asl
        asl
        asl
        sta dc_base
        ora dc_s
        tay
        ldx dc_t
        lda trk_main_hi,x
        sta e_ptr+1
        lda #0
        sta e_ptr
        lda (e_ptr),y
        sta dc_v
        lda trk_fx_hi,x
        sta e_ptr+1
        lda (e_ptr),y
        sta dc_fx
        lda dc_v
        cmp trk_empty,x
        bne dc_has
        lda #$2e                ; empty step
        sta dc_c1
        lda #$20
        sta dc_c2
        lda #11
        sta dc_col
        lda dc_s
        and #3
        bne dc_e1
        lda #12
        sta dc_col
dc_e1   cpx #2                  ; bass: tail of a long note?
        bne dc_put
        lda dc_s
        sta dc_k
tl_l    dec dc_k
        bmi dc_put
        lda dc_base
        ora dc_k
        tay
        lda BS_NT,y
        cmp #$ff
        beq tl_l
        cmp #$80                ; a hat: no tail
        bcs dc_put
        lda dc_s
        sec
        sbc dc_k
        cmp BS_LN,y
        bcs dc_put
        lda #$3d
        sta dc_c1
        sta dc_c2
        lda #5
        sta dc_col
        jmp dc_put
dc_has  lda trk_col,x
        sta dc_col
        txa
        bne dc_1
        lda dc_v                ; amen: slice name
        asl
        tay
        lda slice_names,y
        sta dc_c1
        lda slice_names+1,y
        sta dc_c2
        jmp dc_attr
dc_1    cpx #1
        bne dc_2
        lda dc_v                ; pad: chord (2 letters) or STOP
        cmp #$ff
        bne dc_1b
        lda #19
        sta dc_c1
        lda #20
        sta dc_c2
        jmp dc_attr
dc_1b   sec
        sbc #1
        sta dc_k
        asl
        adc dc_k
        tay
        lda pad_names,y
        sta dc_c1
        lda pad_names+1,y
        sta dc_c2
        jmp dc_attr
dc_2    lda dc_v                ; bass / synth: note name (or hat h1..h3)
        bpl dc_2n
        and #3
        clc
        adc #$31
        sta dc_c2
        lda #8
        sta dc_c1
        lda #1
        sta dc_col
        jmp dc_attr
dc_2n   ldy #0
dc_oct  cmp #12
        bcc dc_nn
        sbc #12
        iny
        bne dc_oct
dc_nn   asl
        tay
        lda note_nm,y
        sta dc_c1
        lda note_nm+1,y
        sta dc_c2
        lda dc_fx               ; slide
        and #2
        beq dc_attr
        cpx #2
        bne dc_attr
        lda #$3e
        sta dc_c2
dc_attr lda dc_fx               ; colour: accent/ghost < ratchet < probability
        and #1
        beq dc_a1
        lda #8
        sta dc_col
dc_a1   lda dc_fx
        and #$30
        beq dc_a2
        lda #1
        sta dc_col
dc_a2   lda dc_fx
        and #$0c
        beq dc_put
        lda #4
        sta dc_col
dc_put  ldx dc_t                ; steps past the track length: dimmed
        lda edit_pat
        ora trk_x16,x
        tay
        lda dc_s
        cmp P_LEN,y
        bcc dc_in
        lda #11
        sta dc_col
        lda dc_c1
        cmp #$2e
        bne dc_in
        lda #$20
        sta dc_c1
dc_in   cpx cur_t               ; cursor

        bne dc_p1
        lda dc_s
        cmp cur_s
        bne dc_p1
        lda #7
        sta dc_col
dc_p1   lda dc_col
        sta txt_col
        lda #0                  ; playhead = reversed
        ldx dc_t
        ldy ph_old,x
        cpy dc_s
        bne dc_p2
        lda #$80
dc_p2   sta dc_rv
        lda dc_s
        asl
        clc
        adc #GRID_COL
        tay
        lda dc_c1
        ora dc_rv
        jsr put_char
        lda dc_c2
        ora dc_rv
        jmp put_char

update_playheads
        ldx #0
up_l    lda #$ff
        ldy playing
        beq up_n
        ldy play_pat
        cpy edit_pat
        bne up_n
        lda ts,x
        bmi up_n
        and #15
up_n    cmp ph_old,x
        beq up_nx
        sta up_new
        stx up_x
        lda ph_old,x
        bmi up_s
        jsr ph_flip
up_s    ldx up_x
        lda up_new
        sta ph_old,x
        bmi up_nx
        jsr ph_flip
        ldx up_x
up_nx   inx
        cpx #4
        bne up_l
        rts

ph_flip                         ; X = track, A = step: reverse the cell
        asl
        clc
        adc #GRID_COL
        tay
        txa
        clc
        adc #GRID_ROW
        tax
        jsr set_row
        lda (m_ptr),y
        eor #$80
        sta (m_ptr),y
        iny
        lda (m_ptr),y
        eor #$80
        sta (m_ptr),y
        rts

draw_insp                       ; the step under the cursor, its fields
        ldx #INSP_ROW
        jsr set_row
        lda #15
        sta txt_col
        ldy #0
        lda cur_t
        asl
        asl
        tax
        lda #4
        sta cnt
di_n    lda trk_names,x
        jsr put_char
        inx
        dec cnt
        bne di_n
        lda #$20
        jsr put_char
        lda #1
        sta txt_col
        lda cur_s
        clc
        adc #1
        jsr put_dec2
        lda #$3a
        jsr put_char
        lda #$20
        jsr put_char
        sty di_y
        jsr ed_main
        lda (e_ptr),y
        cmp trk_empty,x
        bne di_has
        ldy di_y
        lda #11
        sta txt_col
        jsr put_inl
        !scr "empty (space)", 0
        jmp put_to40
di_has  lda #0
        sta di_f
di_fl   lda cur_t
        asl
        asl
        ora di_f
        tax
        lda fld_tab,x
        bmi di_end
        sta di_ft
        lda #15
        ldx di_f
        cpx cur_f
        bne di_c
        lda #7
di_c    sta txt_col
        ldy di_y
        lda di_ft
        asl
        tax
        lda ft_lbl,x
        jsr put_char
        lda ft_lbl+1,x
        jsr put_char
        sty di_y
        lda cur_ft
        pha
        lda di_ft
        sta cur_ft
        jsr ed_get
        sta di_v
        pla
        sta cur_ft
        ldy di_y
        jsr put_fval
        lda #$20
        jsr put_char
        sty di_y
        inc di_f
        lda di_f
        cmp #4
        bne di_fl
di_end  jsr ed_fx               ; flags
        lda (e_ptr),y
        sta di_v
        ldy di_y
        lda #8
        sta txt_col
        lda cur_t
        cmp #1
        beq di_cl
        lda di_v
        and #1
        beq di_sl
        lda cur_t
        bne di_ac
        jsr put_inl
        !scr "gh ", 0
        jmp di_sl
di_ac   jsr put_inl
        !scr "ac ", 0
di_sl   lda cur_t
        cmp #2
        bne di_cl
        lda di_v
        and #2
        beq di_cl
        jsr put_inl
        !scr "sl", 0
di_cl   jmp put_to40

put_fval                        ; di_v in the format of field di_ft, 3 columns
        lda di_ft
        bne pf_1
        lda di_v                ; slice
        asl
        tax
        lda slice_names,x
        jsr put_char
        lda slice_names+1,x
        jsr put_char
        lda #$20
        jmp put_char
pf_1    cmp #1
        bne pf_2
        lda di_v                ; pitch -12..+12
        sec
        sbc #12
        bcs pf_1p
        eor #$ff
        adc #1
        pha
        lda #$2d
        bne pf_1s
pf_1p   pha
        lda #$2b
pf_1s   jsr put_char
        pla
        jmp put_dec2
pf_2    cmp #2
        bne pf_3
        lda di_v                ; probability
        asl
        adc di_v
        tax
        lda #3
        sta cnt
pf_2l   lda prob_txt,x
        jsr put_char
        inx
        dec cnt
        bne pf_2l
        rts
pf_3    cmp #3
        bne pf_4
        lda di_v                ; ratchet
        asl
        adc di_v
        tax
        lda #3
        sta cnt
pf_3l   lda rat_txt,x
        jsr put_char
        inx
        dec cnt
        bne pf_3l
        rts
pf_4    cmp #4
        bne pf_5
        lda di_v                ; chord
        cmp #$ff
        bne pf_4c
        jsr put_inl
        !scr "stp", 0
        rts
pf_4c   sec
        sbc #1
        sta cnt
        asl
        adc cnt
        tax
        lda pad_names,x
        jsr put_char
        lda pad_names+1,x
        jsr put_char
        lda pad_names+2,x
        jmp put_char
pf_5    cmp #5
        bne pf_6
        lda di_v                ; note + octave (or hat)
        bpl pf_5a
        and #3
        pha
        lda #8
        jsr put_char
        lda #$31
        sta cnt
        pla
        clc
        adc cnt
        jsr put_char
        lda #$20
        jmp put_char
pf_5a   ldx #0
pf_5o   cmp #12
        bcc pf_5n
        sbc #12
        inx
        bne pf_5o
pf_5n   stx cnt
        asl
        tax
        lda note_nm,x
        jsr put_char
        lda note_nm+1,x
        jsr put_char
        lda cnt
        ora #$30
        jmp put_char
pf_6    lda di_v                ; length
        jmp put_dec3

; --- PARAMS ------------------------------------------------------------------------
draw_params                     ; only the values that changed
        ldx #0
dpa_l   lda par,x
        cmp par_shown,x
        beq dpa_n
        sta par_shown,x
        stx dpa_x
        jsr draw_pcell
        ldx dpa_x
dpa_n   inx
        cpx #NP
        bne dpa_l
        rts

draw_pcell                      ; X = parameter
        lda par_prow,x
        cmp #$ff
        beq dpc_out
        clc
        adc #3
        stx pc_x
        tax
        jsr set_row
        ldx pc_x
        ldy par_pcol,x
        lda pcol_x,y
        tay
        lda #14                 ; per pattern: light blue, global: green
        cpx #NPP
        bcc dpc_c
        lda #13
dpc_c   cpx par_sel
        bne dpc_c2
        lda #7
dpc_c2  sta txt_col
        lda #0
        cpx par_sel
        bne dpc_r
        lda #$80
dpc_r   sta dpc_rv
        txa
        asl
        asl
        clc
        adc pc_x
        tax
        lda #5
        sta cnt
dpc_n   lda par_names,x
        ora dpc_rv
        jsr put_char
        inx
        dec cnt
        bne dpc_n
        ldx pc_x
        jmp put_val
dpc_out rts

put_val                         ; X = parameter, 4 columns at Y
        cpx #P_AFILT            ; amen filter: only in PWM mode
        bne pv_0
        lda par+P_SMODE
        bne pv_0
        jsr put_inl
        !scr "  --", 0
        rts
pv_0    lda par,x
        sta pv_v
        lda par_fmt,x
        beq pv_num
        cmp #1
        beq pv_lbl
        cmp #2
        beq pv_rate
        lda pv_v                ; parameter name: 5 letters, one column to
        asl                     ; the left (over the space after "joyv")
        asl
        clc
        adc pv_v
        tax
        dey
        lda #5
        sta cnt
pv_nl   lda par_names,x
        jsr put_char
        inx
        dec cnt
        bne pv_nl
        rts
pv_num  lda #$20
        jsr put_char
        lda pv_v
        jmp put_dec3
pv_lbl  lda par_lbl,x
        clc
        adc pv_v
        sta pv_t
        asl
        adc pv_t
        tax
        lda #$20
        jsr put_char
        lda #3
        sta cnt
pv_ll   lda labels,x
        jsr put_char
        inx
        dec cnt
        bne pv_ll
        rts
pv_rate lda pv_v
        asl
        adc pv_v
        tax
        lda #$20
        jsr put_char
        lda #3
        sta cnt
pv_rl   lda rate_txt,x
        jsr put_char
        inx
        dec cnt
        bne pv_rl
        rts

; --- PERFORM -----------------------------------------------------------------------
perf_update
        lda scn_dirty           ; one scene row per call
        beq pu_1
        jsr low_bit
        sei
        eor scn_dirty
        sta scn_dirty
        cli
        txa
        jmp draw_scene_row
pu_1    lda mg_dirty            ; one mini grid per call
        beq pu_2
        jsr low_bit
        sei
        eor mg_dirty
        sta mg_dirty
        cli
        txa
        jmp draw_mini
pu_2    lda ui_tick
        cmp pf_tick
        beq pu_out
        sta pf_tick
        and #3
        jsr track_live
        lda pf_tick
        and #3
        cmp #1
        bne pu_3
        jmp draw_joy_if
pu_3    cmp #3
        bne pu_out
        jmp draw_fx_if
pu_out  rts

low_bit                         ; A = mask (not 0) -> X = lowest set bit, A = its mask
        ldx #0
lb_l    lsr
        bcs lb_f
        inx
        bne lb_l
lb_f    lda bitmask,x
        rts

scn_mark                        ; A = scene row to redraw (main or IRQ)
        tax
        php
        sei
        lda bitmask,x
        ora scn_dirty
        sta scn_dirty
        plp
        rts

draw_scene_row                  ; A = scene
        sta ds_s
        clc
        adc #2
        tax
        jsr set_row
        ldy #0
        lda #12                 ; scene letter: white = playing, yellow = next
        sta txt_col
        lda #$20
        sta ds_m
        ldx ds_s
        cpx q_scene
        bne ds_1
        lda #7
        sta txt_col
        lda #$2a
        sta ds_m
ds_1    lda playing
        beq ds_2
        lda mode_scene
        beq ds_2
        cpx cur_scene
        bne ds_2
        lda #1
        sta txt_col
        lda #$3e
        sta ds_m
ds_2    txa
        clc
        adc #1
        jsr put_char
        lda ds_m
        jsr put_char
        lda #$20
        jsr put_char
        lda #$20
        jsr put_char
        lda #0
        sta ds_end
        sta ds_i
ds_sl   lda ds_s
        asl
        asl
        asl
        asl
        ora ds_i
        tax
        lda SCENES,x
        sta ds_v
        lda #0                  ; playing slot = reversed
        sta ds_rv
        lda playing
        beq ds_3
        lda mode_scene
        beq ds_3
        lda ds_s
        cmp cur_scene
        bne ds_3
        lda ds_i
        cmp chain_pos
        bne ds_3
        lda #$80
        sta ds_rv
ds_3    lda ds_i                ; colour: alternate, grey after the end
        and #1
        tax
        lda ds_alt,x
        sta txt_col
        lda ds_v
        cmp #$ff
        bne ds_4
        lda #1
        sta ds_end
ds_4    lda ds_end
        beq ds_5
        lda #11
        sta txt_col
ds_5    lda ds_s
        cmp pc_sc
        bne ds_6
        lda ds_i
        cmp pc_sl
        bne ds_6
        lda #7
        sta txt_col
ds_6    lda ds_v
        cmp #$ff
        bne ds_num
        lda #$20
        ora ds_rv
        jsr put_char
        lda #$2e
        ora ds_rv
        jsr put_char
        jmp ds_nx
ds_num  clc
        adc #1
        ldx #0
ds_d    cmp #10
        bcc ds_d2
        sbc #10
        inx
        bne ds_d
ds_d2   sta ds_v
        txa
        beq ds_d3
        ora #$30
        bne ds_d4
ds_d3   lda #$20
ds_d4   ora ds_rv
        jsr put_char
        lda ds_v
        ora #$30
        ora ds_rv
        jsr put_char
ds_nx   inc ds_i
        lda ds_i
        cmp #16
        beq ds_ne
        jmp ds_sl
ds_ne   rts

draw_mini                       ; A = track: mini grid of the playing pattern
        sta dt_t
        clc
        adc #11
        tax
        jsr set_row
        ldx dt_t
        lda trk_col,x
        sta txt_col
        lda play_pat
        asl
        asl
        asl
        asl
        sta dt_base
        lda trk_main_hi,x
        sta e_ptr+1
        lda #0
        sta e_ptr
        sta dt_s
        ldy #15
dm_l    sty dt_y
        lda dt_base
        ora dt_s
        tay
        lda (e_ptr),y
        ldy dt_y
        ldx dt_t
        cmp trk_empty,x
        beq dm_e
        lda #$51
        bne dm_c
dm_e    lda #$2e
dm_c    sta dt_a
        lda dt_s
        cmp pf_ph,x
        bne dm_p
        lda dt_a
        ora #$80
        sta dt_a
dm_p    lda dt_a
        jsr put_char
        inc dt_s
        lda dt_s
        cmp #16
        bne dm_l
        rts

track_live                      ; A = track: activity bar, playhead, mute
        sta dt_t
        clc
        adc #11
        tax
        jsr set_row
        ldx dt_t
        lda trk_col,x
        sta txt_col
        lda act,x               ; activity bar (8 columns)
        cmp pf_act,x
        beq tl_ph
        sta pf_act,x
        sta dt_a
        ldy #6
        lda #8
        sta cnt
tlb_l   lda #$20
        dec dt_a
        bmi tlb_1
        lda #$a0
tlb_1   jsr put_char
        dec cnt
        bne tlb_l
        ldx dt_t
tl_ph   lda #$ff                ; playhead in the mini grid
        ldy playing
        beq tl_p1
        lda ts,x
        bmi tl_p1
        and #15
tl_p1   cmp pf_ph,x
        beq tl_mu
        sta dt_ph
        lda pf_ph,x
        bmi tl_p2
        clc
        adc #15
        tay
        lda (m_ptr),y
        eor #$80
        sta (m_ptr),y
tl_p2   lda dt_ph
        sta pf_ph,x
        bmi tl_mu
        clc
        adc #15
        tay
        lda (m_ptr),y
        eor #$80
        sta (m_ptr),y
tl_mu   lda mute_eff            ; mute flag
        and bitmask,x
        cmp pf_mute,x
        beq tl_out
        sta pf_mute,x
        ldy #33
        cmp #0
        beq tl_um
        lda #11
        sta txt_col
        jsr put_inl
        !scr "mute", 0
        rts
tl_um   ldx #4
        jmp put_sp
tl_out  rts

draw_joy_if                     ; only when something there changed
        ldx #0
        stx dj_ch
        lda joy
        jsr dj_cmp
        lda par+P_JOYUD
        jsr dj_cmp
        lda par+P_JOYLR
        jsr dj_cmp
        ldy par+P_JOYUD
        lda par,y
        jsr dj_cmp
        ldy par+P_JOYLR
        lda par,y
        jsr dj_cmp
        lda par+P_FIRE
        jsr dj_cmp
        lda dj_ch
        bne draw_joy
        rts
dj_cmp  cmp pj_sig,x
        beq djc_1
        sta pj_sig,x
        inc dj_ch
djc_1   inx
        rts

draw_fx_if
        lda fx_bits
        cmp pf_fx
        bne dfi_1
        rts
dfi_1   sta pf_fx
        jmp draw_fx

perf_reset                      ; new PERFORM page: everything is drawn again
        ldx #3
prs_l   lda #$fe
        sta pf_act,x
        sta pf_mute,x
        lda #$ff
        sta pf_ph,x
        dex
        bpl prs_l
        ldx #5
        lda #$fe
prs_2   sta pj_sig,x
        dex
        bpl prs_2
        sta pf_fx
        lda #$ff
        sta scn_dirty
        lda #$0f
        sta mg_dirty
        rts

draw_joy
        ldx #16
        jsr set_row
        lda joy
        and #3
        ldx par+P_JOYUD
        jsr dj_line
        ldx #17
        jsr set_row
        lda joy
        and #12
        ldx par+P_JOYLR
        jsr dj_line
        ldx #18                 ; fire
        jsr set_row
        lda #12
        ldx joy
        cpx #$10
        bcc dj_f
        lda #1
dj_f    sta txt_col
        ldy #8
        ldx #P_FIRE
        jmp put_val
dj_line                         ; A = active, X = parameter
        stx dj_p
        tay
        lda #12
        cpy #0
        beq dj_1
        lda #1
dj_1    sta txt_col
        ldy #8
        lda dj_p
        asl
        asl
        clc
        adc dj_p
        tax
        lda #5
        sta cnt
dj_n    lda par_names,x
        jsr put_char
        inx
        dec cnt
        bne dj_n
        ldx dj_p
        jmp put_val

draw_fx
        ldx #19
        jsr set_row
        ldy #8
        ldx #0
df_l    lda fx_bits
        and fx_mask,x
        beq df_0
        lda #1
        bne df_1
df_0    lda #11
df_1    sta txt_col
        stx df_x
        txa
        asl
        asl
        asl
        tax
        lda #7
        sta cnt
df_c    lda fx_names,x
        jsr put_char
        inx
        dec cnt
        bne df_c
        ldx df_x
        inx
        cpx #4
        bne df_l
        rts
