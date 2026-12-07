; ===========================================================================
;  IRQ (CIA1 timer A, 24 PPQN): sequencer, sound engine, keyboard, effects
; ===========================================================================
FX_ROLL  = 1
FX_CRUSH = 2
FX_FILT  = 4
FX_DRUMS = 8

irq
        pha
        txa
        pha
        tya
        pha
        lda $dc0d
        lsr
        bcc irq_x               ; not our timer (e.g. MIDI cartridge)
        lda ap_on               ; hard real time: the prepared amen hit ...
        beq irq_0
        jsr amen_fire
irq_0   lda playing             ; ... and the MIDI clock
        beq irq_1
        lda #$f8
        jsr midi_send
irq_1   inc ui_tick
        inc t_pend
        lda in_seq              ; sequencer already running (we interrupted it):
        bne irq_x               ; it takes this tick too
        inc in_seq
irq_l   lda t_pend              ; all ticks that came, interrupts on
        beq irq_se
        dec t_pend
        lda ap_on               ; armed hit whose tick has come meanwhile
        beq irq_2
        jsr amen_fire
irq_2   cli
        lda playing
        beq irq_3
        jsr seq_tick
        jsr voice_tick
irq_3   jsr fx_update
        jsr vis_tick
        sei
        jmp irq_l
irq_se  dec in_seq
        lda in_eng              ; we interrupted the engine: it goes on after us
        bne irq_x
        inc in_eng
        cli
        jsr engine_tick
        jsr kbd_scan
        sei
        dec in_eng
irq_x   pla
        tay
        pla
        tax
        pla
        rti

; --- sequencer ---------------------------------------------------------------
; A step is decided one tick early (pre_step): amen hit prepared, voices get a
; hard restart (gate off, release 0) one tick before they are hit. The bar
; change (scene / pattern, sound snapshot) happens one tick before that.
seq_tick
        inc tick
        lda tick
        cmp #12
        bcc st1
        lda #0
        sta tick
st1     cmp #10
        bne st2
        lda gstep               ; next step starts a bar?
        clc
        adc #1
        and #15
        bne st_ev
        jsr bar_boundary
        jmp st_ev
st2     cmp #11
        beq st_pre
        lda par+P_SWING
        clc
        adc #5
        cmp tick
        bne st_ev
st_pre  jsr pre_step
st_ev   jsr roll_tick
        jmp process_events

pre_step
        inc gstep
        ldx #0
ps_l    lda cur_div,x
        sec
        sbc #1
        and gstep
        bne ps_n
        lda ts,x                ; next step, wraps at the track length
        clc
        adc #1
        cmp cur_len,x
        bcc ps_w
        lda #0
ps_w    sta ts,x
        stx ps_x
        jsr schedule
        ldx ps_x
ps_n    inx
        cpx #4
        bne ps_l
        rts

bar_boundary
        jsr set_divs            ; dividers edited during the bar
        lda q_scene
        bmi bb_chain
        tax                     ; start the queued scene from its first slot
        lda #$ff
        sta q_scene
        lda #1
        sta top_dirty
        txa
        asl
        asl
        asl
        asl
        tay
        lda SCENES,y
        bmi bb_out              ; empty scene
        stx cur_scene
        ldx #$ff                ; all scene rows (markers move)
        stx scn_dirty
        ldx #0
        stx chain_pos
        inx
        stx mode_scene
        ldx #$ff
        stx ts
        stx ts+1
        stx ts+2
        stx ts+3
        jmp load_pat
bb_chain
        lda mode_scene
        beq bb_pat
        inc chain_pos
        lda chain_pos
        cmp #16
        bcs bb_wrap
        jsr scene_slot
        bpl bb_have
bb_wrap lda #0
        sta chain_pos
        jsr scene_slot
bb_have ldx #1
        stx top_dirty
        pha
        lda cur_scene           ; the chain position moved
        jsr scn_mark
        pla
        cmp play_pat
        beq bb_out
        jmp load_pat
bb_pat  lda edit_pat            ; pattern mode: play the edited pattern,
        cmp play_pat            ; the sound stays as it is
        beq bb_out
        sta play_pat
        jsr ts_reset
        jsr set_divs
        lda #1
        sta grid_dirty
        sta top_dirty
        lda #$0f
        sta mg_dirty
bb_out  rts

ts_reset                        ; all tracks start again from step 1
        ldx #$ff
        stx ts
        stx ts+1
        stx ts+2
        stx ts+3
        rts

scene_slot                      ; A = SCENES[cur_scene*16 + chain_pos]
        lda cur_scene
        asl
        asl
        asl
        asl
        ora chain_pos
        tay
        lda SCENES,y
        rts

load_pat                        ; A = pattern: start it with its saved sound
        sta play_pat
        jsr ts_reset            ; another pattern: every track from step 1
        jsr set_divs
        jsr snap_load
        lda #1
        sta grid_dirty
        sta pat_new
        lda #$0f
        sta mg_dirty
        rts

set_divs                        ; a track whose divider changes restarts at the bar
        lda play_pat
        tay
        ldx #0
sd_l    lda P_DIV,y
        cmp cur_div,x
        beq sd_n
        sta cur_div,x
        lda #$ff                ; (otherwise a /2 track ending its first half
        sta ts,x                ; would go on from step 9 in a /1 pattern)
sd_n    lda P_LEN,y
        sta cur_len,x
        tya
        clc
        adc #16
        tay
        inx
        cpx #4
        bne sd_l
        rts

snap_load                       ; sound of play_pat -> live parameters
        lda #<SNAP
        sta i_ptr
        lda #>SNAP
        sta i_ptr+1
        ldx #0
sl_l    ldy play_pat
        lda (i_ptr),y
        sta par,x
        lda i_ptr
        clc
        adc #16
        sta i_ptr
        bcc sl_n
        inc i_ptr+1
sl_n    inx
        cpx #NPP
        bne sl_l
        jsr calc_vol
        jsr upd_rate
        jsr apply_mute
        lda #1
        sta need_out
        sta par_dirty
        sta top_dirty
        lda #0
        sta snd_dirty
        rts

; --- one step of track X: probability, ratchet -> events --------------------
schedule
        lda play_pat
        asl
        asl
        asl
        asl
        ora ts,x
        sta ev_idx,x
        tay
        txa
        beq sc_a
        cmp #1
        beq sc_p
        cmp #2
        beq sc_b
        lda SY_NT,y
        cmp #$ff
        beq sc_no
        lda SY_FX,y
        jmp sc_go
sc_a    lda AM_SL,y
        bmi sc_no
        lda AM_FX,y
        jmp sc_go
sc_p    lda PD_TY,y
        beq sc_no
        lda PD_FX,y
        jmp sc_go
sc_b    lda BS_NT,y
        cmp #$ff
        beq sc_no
        lda BS_FX,y
sc_go   sta sc_fx
        lsr
        lsr
        and #3
        beq sc_hit
        sta sc_t                ; 1 = 75%, 2 = 50%, 3 = 25%
        jsr rnd
        and #3
        cmp sc_t
        bcc sc_no
sc_hit  lda #0
        sta ev_c+4,x
        sta ev_c+8,x
        sta ev_g,x
        lda #2                  ; hit next tick (hard restart now)
        cpx #0
        bne sc_h2
        jsr amen_arm            ; amen: prepared right away
        ldx #0
        lda #1                  ; (counter only runs out, nothing else to do)
sc_h2   sta ev_c,x
        lda sc_fx
        lsr
        lsr
        lsr
        lsr
        and #3
        beq sc_no
        sta sc_t
        lda cur_div,x           ; spacing: x2 = 3*div, x3 = 2*div ticks
        asl
        ldy sc_t
        cpy #1
        bne sc_sp
        adc cur_div,x
sc_sp   sta sc_sp_v
        sec
        sbc #1
        sta ev_g,x              ; gate of ratchet hits
        lda sc_sp_v
        clc
        adc #2
        sta ev_c+4,x
        cpy #1
        beq sc_no
        clc
        adc sc_sp_v
        sta ev_c+8,x
sc_no   rts

process_events
        lda ev_c                ; quick: nothing pending?
        ora ev_c+1
        ora ev_c+2
        ora ev_c+3
        ora ev_c+4
        ora ev_c+5
        ora ev_c+6
        ora ev_c+7
        ora ev_c+8
        ora ev_c+9
        ora ev_c+10
        ora ev_c+11
        beq pe_echo
        ldy #0                  ; amen first: it is the most timing critical
pe_l    lda ev_c,y
        beq pe_n
        sec
        sbc #1
        sta ev_c,y
        beq pe_fire
        cmp #1
        bne pe_n
        tya                     ; one tick before: hard restart of the voices,
        and #3                  ; amen hit prepared
        beq pe_am
        cmp #2
        bcc pe_n
        tax
        sty pe_y
        jsr voice_hr
        ldy pe_y
        jmp pe_n
pe_am   sty pe_y
        jsr amen_arm
        ldy pe_y
        jmp pe_n
pe_fire sty pe_y
        lda #0
        cpy #4
        bcc pe_f1
        lda #1
pe_f1   sta e_sub
        tya
        and #3
        tax
        jsr fire
        ldy pe_y
pe_n    iny
        cpy #12
        bne pe_l
pe_echo lda echo_c
        ora echo_c+1
        ora echo_c+2
        ora echo_c+3
        bne pe_e0
        rts
pe_e0   ldy #3                  ; synth echoes
pe_e    lda echo_c,y
        beq pe_en
        sec
        sbc #1
        sta echo_c,y
        beq pe_ef
        cmp #1
        bne pe_en
        sty pe_y
        ldx #3
        jsr voice_hr
        ldy pe_y
        jmp pe_en
pe_ef   lda mute_eff
        and #8
        bne pe_en
        sty pe_y
        lda echo_l,y
        sta e_lvl
        jsr syn_play
        lda s_note
        bpl pe_nt
        lda #7                  ; echo of a hat: yellow
        sta vis_c3
        lda #2
        sta s_gcnt
        bne pe_y2
pe_nt   lda #13                 ; VIS: echo light green
        sta vis_c3
        lda par+P_SGATE
        sta s_gcnt
pe_y2   ldy pe_y
pe_en   dey
        bpl pe_e
        rts

fire                            ; X = track, e_sub = ratchet hit
        lda mute_eff
        and bitmask,x
        bne f_out
        ldy ev_idx,x
        txa
        bne f_1
        lda fx_bits             ; roll owns the amen while held
        and #FX_ROLL
        bne f_out
        rts                     ; (amen: prepared by amen_arm, started in the IRQ)
f_1     cmp #1
        bne f_2
        lda e_sub
        bne f_out
        jmp trig_pad
f_2     cmp #2
        bne f_3
        jmp trig_bass
f_3     jmp trig_syn
f_out   rts

amen_arm                        ; amen hit next tick (mute / roll decided now)
        lda mute_eff
        and #1
        bne aa_out
        lda fx_bits             ; roll owns the amen while held
        and #FX_ROLL
        bne aa_out
        ldy ev_idx
        sty last_amen
        lda #1
        sta has_amen
        jmp amen_prep
aa_out  rts

voice_hr                        ; X = 2 bass / 3 synth
        lda mute_eff
        and bitmask,x
        bne hr_out
        cpx #2
        bne hr_s
        lda b_slide             ; legato into the next note: no restart
        beq hr_b
        lda b_gate
        bne hr_out
hr_b    lda b_cw
        sta SID+4
        lda #0
        sta SID+6
        sta b_gate
        sta b_gcnt
        sta b_gcnt+1
hr_out  rts
hr_s    lda s_cw
        sta SID+11
        lda #0
        sta SID+13
        sta s_gcnt
        rts

roll_tick                       ; effect: repeat the last amen hit every 1/32
        lda fx_bits
        and #FX_ROLL
        beq rt_out
        lda has_amen
        beq rt_out
        dec roll_c
        bne rt_out
        lda #3
        sta roll_c
        lda mute_eff
        and #1
        bne rt_out
        ldy last_amen
        jmp trig_amen
rt_out  rts

; --- AMEN ----------------------------------------------------------------------
trig_amen                       ; Y = index: hit now (roll)
        jsr amen_prep
        jmp amen_fire

amen_prep                       ; Y = index: everything for the next hit
        lda AM_FX,y
        and #1
        sta ap_ghost
        beq ta_f
        lda ghost_pg
        bne ta_v
ta_f    lda amen_pg
ta_v    sta ap_pg
        lda AM_SL,y
        and #7
        tax
        stx ap_slice
        lda slice_start,x
        sta ap_start
        lda slice_end,x
        sta ap_end
        lda cur_rate
        asl
        asl
        asl
        asl
        asl
        ora AM_PT,y
        tax
        lda amen_inc_f,x
        sta ap_incf
        lda amen_inc_i,x
        sta ap_inci
        cmp #1                  ; increment exactly 1.0 -> fast path
        bne ta_slow
        lda amen_inc_f,x
        bne ta_slow
        lda #$2c
        bne ta_adv
ta_slow lda #$4c
ta_adv  sta ap_adv
        lda #1
        sta ap_on
        rts

amen_fire                       ; first thing in the IRQ: start the prepared hit
        lda #0
        sta ap_on
        lda #$ff                ; no end while we change it
        sta a_end+1
        lda ap_pg
        sta a_vol+2
        lda ap_incf
        sta a_incf+1
        lda ap_inci
        sta a_inci+1
        lda ap_adv
        sta a_adv
        sta a_adv2
        lda #0
        sta a_frac+1
        sta a_rd+1
        lda ap_start
        sta a_rd+2
        lda ap_end
        sta a_end+1
        lda #4                  ; VIS: square flashes 4 ticks
        sta vis_am
        lda ap_slice
        sta vis_sl
        lda ap_ghost
        sta last_ghost
        bne af_g
        lda #8
        sta act
        lda par+P_ESRC
        cmp #3
        bne af_out
        lda par+P_EDEP
        asl
        asl
        asl
        asl
        sta fenv
af_out  rts
af_g    lda #4
        sta act
        rts

amen_silence
        lda #$ff
        sta a_end+1
        lda #$4c
        sta a_adv
        sta a_adv2
        lda #0
        sta a_incf+1
        sta a_inci+1
        sta a_rd+1
        lda #SILENCE_PAGE
        sta a_rd+2
        rts

; --- PAD -------------------------------------------------------------------------
trig_pad                        ; Y = index
        lda PD_TY,y
        cmp #$ff
        beq tp_stop
        sec
        sbc #1
        sta cur_pad_k
        lda PD_PT,y
        sta cur_pad_p
        lda #1
        sta pad_on
        lda #8
        sta act+1
        jmp pad_apply
tp_stop lda #0
        sta pad_on

pad_apply                       ; from IRQ, or from the main loop under SEI
        lda #$ff
        sta p_end+1
        lda pad_on
        beq pa_off
        lda mute_eff
        and #2
        bne pa_off
        lda par+P_SMODE         ; PWM: not enough CPU time for the pad
        bne pa_off
        lda par+P_PLVL
        beq pa_off
        lda cur_pad_k
        asl
        clc
        adc #>pad0_inc_f
        sta i_ptr2+1
        lda #0
        sta i_ptr2
        lda cur_rate
        asl
        asl
        asl
        asl
        asl
        ora cur_pad_p
        tay
        lda (i_ptr2),y
        sta p_incf+1
        inc i_ptr2+1
        lda (i_ptr2),y
        sta p_inci+1
        lda pad_pg
        sta p_vol+2
        ldx cur_pad_k
        lda #0
        sta p_frac+1
        sta p_rd+1
        lda pad_start,x
        sta p_loop+1
        sta p_rd+2
        lda pad_end,x
        sta p_end+1
        lda #<nmi_b             ; chain A -> B -> A ...
        sta a_swap+1
        lda #<nmi_a
        sta b_swap+1
        lda $fffa
        cmp #<nmi_c
        bne pa_on
        lda #<nmi_a
        sta $fffa
pa_on   rts
pa_off  lda #<nmi_c             ; A/B switch to C within two samples
        sta a_swap+1
        sta b_swap+1
        sta $fffa
        lda #0
        sta p_incf+1
        sta p_inci+1
        sta p_rd+1
        sta mix_p+1
        lda #SILENCE_PAGE
        sta p_rd+2
        rts

; --- BASS (voice 1) --------------------------------------------------------------
trig_bass                       ; Y = index
        sty tb_idx
        lda BS_NT,y
        bpl tb_note
        jmp tb_hat
tb_note tax
        lda freq_lo,x
        sta b_tgt
        lda freq_hi,x
        sta b_tgt+1
        lda e_sub
        bne tb_new
        lda b_slide             ; previous note slides and still sounds: glide
        beq tb_new
        lda b_gate
        beq tb_new
        lda #1
        sta b_gliding
        jmp tb_com
tb_new  lda #0
        sta b_gliding
        lda b_tgt
        sta b_frq
        sta SID+0
        lda b_tgt+1
        sta b_frq+1
        sta SID+1
        lda #0
        sta SID+5
        lda BS_FX,y             ; accent: level +2
        and #1
        asl
        clc
        adc par+P_BLVL
        asl
        asl
        asl
        asl
        ora par+P_BDEC
        sta SID+6
        lda #0
        sta b_hat
        lda b_wave
        sta b_cw
        sta SID+4
        ora #1
        sta SID+4
        lda #1
        sta b_gate
        jsr route_now
tb_com  ldy tb_idx
        lda e_sub
        bne tb_gate
        lda BS_FX,y
        and #2
        sta b_slide
tb_gate lda ev_g+2
        beq tb_norm
        sta b_gcnt
        lda #0
        sta b_gcnt+1
        jmp tb_env
tb_norm lda BS_LN,y             ; gate = ((len-1)*6 + BGATE [+6 slide]) * divider
        sec
        sbc #1
        sta tb_t
        asl
        adc tb_t
        asl
        clc
        adc par+P_BGATE
        ldx b_slide
        beq tb_ns
        clc
        adc #6
tb_ns   sta b_gcnt
        lda #0
        sta b_gcnt+1
        ldx cur_div+2
tb_mul  cpx #1
        beq tb_env
        asl b_gcnt
        rol b_gcnt+1
        txa
        lsr
        tax
        jmp tb_mul
tb_env  lda BS_FX,y             ; VIS: accent light red
        and #1
        tax
        lda vis_bcol,x
        sta vis_c2
        lda #8
        sta act+2
        lda par+P_ESRC
        cmp #1
        bne tb_out
        lda par+P_EDEP          ; filter envelope, accent x1.5
        asl
        asl
        asl
        asl
        sta fenv
        lda BS_FX,y
        and #1
        beq tb_out
        lda fenv
        lsr
        clc
        adc fenv
        bcc tb_e2
        lda #$ff
tb_e2   sta fenv
tb_out  rts

tb_hat  and #3                  ; hat: noise, gate 1 tick, release short / mid / long
        tax
        lda hat_rel,x
        sta tb_t
        lda #0
        sta b_gliding
        sta b_slide
        sta SID+0
        sta SID+5
        lda #HAT_FHI
        sta SID+1
        lda BS_FX,y             ; accent: level +2
        and #1
        asl
        clc
        adc par+P_BLVL
        asl
        asl
        asl
        asl
        ora tb_t
        sta SID+6
        lda #1
        sta b_hat
        sta b_gate
        lda #2                  ; counted down in this tick too: 1 tick of gate
        sta b_gcnt
        lda #7                  ; VIS: hats yellow
        sta vis_c2
        lda #0
        sta b_gcnt+1
        lda #$80
        sta b_cw
        sta SID+4
        ora #1
        sta SID+4
        lda #8
        sta act+2
        jmp route_now

; --- SYNTH (voice 2) + echo ------------------------------------------------------
trig_syn                        ; Y = index
        lda SY_NT,y
        sta s_note
        lda SY_FX,y             ; accent: level +2
        and #1
        asl
        clc
        adc par+P_SLVL
        sta e_lvl
        jsr syn_play
        lda #8
        sta act+3
        lda s_note
        bpl ts_nn
        lda #7                  ; hat: yellow, gate 1 tick
        sta vis_c3
        lda #2
        bne ts_g
ts_nn   lda #5
        sta vis_c3
        lda ev_g+3
        bne ts_g
        lda par+P_SGATE
        ldx cur_div+3
ts_m    cpx #1
        beq ts_g
        asl
        pha
        txa
        lsr
        tax
        pla
        jmp ts_m
ts_g    sta s_gcnt
        lda e_sub
        bne ts_out
        lda par+P_ESRC
        cmp #2
        bne ts_ech
        lda par+P_EDEP
        asl
        asl
        asl
        asl
        sta fenv
ts_ech  ldy #3                  ; new note: echoes again
        lda #0
ts_c    sta echo_c,y
        dey
        bpl ts_c
        lda par+P_SLVL
        sta e_cur
        lda par+P_ECHOT         ; spacing in 1/16 = ECHOT * 6 ticks
        asl
        adc par+P_ECHOT
        asl
        sta e_sp
        lda #1
        sta e_t
        ldy #0
ts_l    cpy par+P_ECHON
        bcs ts_out
        lda e_cur               ; level *= ECHOF / 16
        ldx par+P_ECHOF
        jsr mul4x4
        beq ts_out
        sta e_cur
        sta echo_l,y
        lda e_t
        clc
        adc e_sp
        sta e_t
        sta echo_c,y
        iny
        cpy #4
        bne ts_l
ts_out  rts

syn_play                        ; s_note, e_lvl
        inc s_gen
        ldy s_note
        bpl sp_note
        jmp sp_hat
sp_note lda freq_lo,y
        sta s_frq
        sta SID+7
        lda freq_hi,y
        sta s_frq+1
        sta SID+8
        lda #0
        sta SID+12
        lda e_lvl
        asl
        asl
        asl
        asl
        ora par+P_SDEC
        sta SID+13
        lda #0
        sta s_hat
        lda s_wave
        sta s_cw
        sta SID+11
        ora #1
        sta SID+11
        jmp route_now
sp_hat  tya                     ; hat: noise, release short / mid / long
        and #3
        tax
        lda #0
        sta s_frq
        sta SID+7
        sta SID+12
        lda #HAT_FHI
        sta s_frq+1
        sta SID+8
        lda e_lvl
        asl
        asl
        asl
        asl
        ora hat_rel,x
        sta SID+13
        lda #1
        sta s_hat
        lda #$80
        sta s_cw
        sta SID+11
        ora #1
        sta SID+11
        jmp route_now

route_now                       ; $d417: resonance + routing (hats skip the filter)
        lda par+P_RES
        asl
        asl
        asl
        asl
        ldx b_hat
        bne rn_1
        ora par+P_BFILT
rn_1    ldx s_hat
        bne rn_2
        ldx par+P_SFILT
        beq rn_2
        ora #2
rn_2    ldx par+P_SMODE         ; voice 3 into the filter only in PWM mode
        beq rn_3
        ldx par+P_AFILT
        beq rn_3
        ora #4
rn_3    sta SID+$17
        rts

; A = a (0..15), X = b (0..15) -> A = a*b/16, Z flag set
mul4x4
        sta m4_a
        lda #0
        cpx #0
        beq m4_out
m4_l    clc
        adc m4_a
        dex
        bne m4_l
m4_out  lsr
        lsr
        lsr
        lsr
        rts

; fast unsigned multiply (quarter squares): A * X -> A = high, fm_lo = low
; two copies: fmul for the interruptible engine, fmulv for the critical part
fmul    sta fm1+1
        sta fm3+1
        eor #$ff
        sta fm2+1
        sta fm4+1
        sec
fm1     lda SQ1_LO,x
fm2     sbc SQ2_LO,x
        sta fm_lo
fm3     lda SQ1_HI,x
fm4     sbc SQ2_HI,x
        rts
fmulv   sta fv1+1
        sta fv3+1
        eor #$ff
        sta fv2+1
        sta fv4+1
        sec
fv1     lda SQ1_LO,x
fv2     sbc SQ2_LO,x
        sta fv_lo
fv3     lda SQ1_HI,x
fv4     sbc SQ2_HI,x
        rts

gen_sq                          ; SQ1[x] = x*x/4 (x 0..511), SQ2[x] = SQ1[|x-255|]
        lda #0
        sta gs_v
        sta gs_v+1
        sta gs_x
        sta gs_x+1
gs_l    lda gs_x                ; f(x) = f(x-1) + floor(x/2)
        sta i_ptr
        lda gs_x+1
        clc
        adc #>SQ1_LO
        sta i_ptr+1
        ldy #0
        lda gs_v
        sta (i_ptr),y
        lda i_ptr+1
        clc
        adc #2
        sta i_ptr+1
        lda gs_v+1
        sta (i_ptr),y
        inc gs_x
        bne gs_1
        inc gs_x+1
gs_1    lda gs_x+1
        cmp #2
        beq gs_2
        lsr
        lda gs_x
        ror
        clc
        adc gs_v
        sta gs_v
        lda gs_v+1
        adc #0
        sta gs_v+1
        jmp gs_l
gs_2    ldx #0                  ; SQ2[x] = SQ1[255-x] for x < 256 ...
gs_3    txa
        eor #$ff
        tay
        lda SQ1_LO,y
        sta SQ2_LO,x
        lda SQ1_HI,y
        sta SQ2_HI,x
        lda SQ1_LO+1,x          ; ... and SQ2[256+x] = SQ1[x+1]
        sta SQ2_LO+256,x
        lda SQ1_HI+1,x
        sta SQ2_HI+256,x
        inx
        bne gs_3
        rts

rnd                             ; 16 bit Galois LFSR -> A
        lsr rseed+1
        ror rseed
        bcc rn1
        lda rseed+1
        eor #$b4
        sta rseed+1
rn1     lda rseed
        rts

; ===========================================================================
;  Voices, every tick while playing (critical part): gates, slide, filter env
; ===========================================================================
voice_tick
        lda b_gcnt              ; bass gate
        ora b_gcnt+1
        beq vt_gl
        lda b_gcnt
        bne vt_b1
        dec b_gcnt+1
vt_b1   dec b_gcnt
        lda b_gcnt
        ora b_gcnt+1
        bne vt_gl
        lda b_cw
        sta SID+4
        lda #0
        sta b_gate
vt_gl   lda b_gliding           ; slide: f += (target - f) / 4
        beq vt_syn
        sec
        lda b_tgt
        sbc b_frq
        sta vt_lo
        lda b_tgt+1
        sbc b_frq+1
        sta vt_hi
        cmp #$80
        ror vt_hi
        ror vt_lo
        lda vt_hi
        cmp #$80
        ror vt_hi
        ror vt_lo
        lda vt_hi
        bne vt_g0
        lda vt_lo
        beq vt_snap
        bne vt_gadd
vt_g0   cmp #$ff
        bne vt_gadd
        lda vt_lo
        cmp #$ff
        bne vt_gadd
vt_snap lda b_tgt
        sta b_frq
        lda b_tgt+1
        sta b_frq+1
        lda #0
        sta b_gliding
        jmp vt_gw
vt_gadd clc
        lda b_frq
        adc vt_lo
        sta b_frq
        lda b_frq+1
        adc vt_hi
        sta b_frq+1
vt_gw   lda b_frq
        sta SID+0
        lda b_frq+1
        sta SID+1
vt_syn  lda s_gcnt              ; synth gate
        beq vt_env
        dec s_gcnt
        bne vt_env
        lda s_cw
        sta SID+11
vt_env  lda fenv                ; filter envelope decay
        beq vt_out
        ldy par+P_EDEC
        ldx fdec_tab,y
        jsr fmulv
        sta fenv
vt_out  rts

; ===========================================================================
;  Sound engine, every tick (may be interrupted by the next tick)
; ===========================================================================
engine_tick
        lda ui_tick             ; two of the four LFOs per tick
        and #1
        tax
        jsr lfo_calc
        inx
        inx
        jsr lfo_calc
        lda ui_tick
        and #1
        bne et_odd
        clc                     ; bass PW = $800 + lfo 0
        lda lfo_lo
        sta SID+2
        lda lfo_hi
        adc #$08
        sta SID+3
        lda #0
        ldx par+P_FLFOD         ; filter LFO: +-(mag * depth / 16)
        beq et_fp
        lda lfo_mag+2
        ldy depth16,x
        tax
        tya
        jsr fmul
        ldx lfo_neg+2
        beq et_fp
        eor #$ff
        clc
        adc #1
et_fp   sta flfo
        jmp et_filt
et_odd  clc                     ; synth PW = $800 + lfo 1
        lda lfo_lo+1
        sta SID+9
        lda lfo_hi+1
        adc #$08
        sta SID+10
        ldx par+P_VIBD          ; vibrato: delta = freq_hi * mag * depth / 128
        beq et_filt
        lda s_gen
        sta et_gen
        lda lfo_mag+3
        ldy depth16,x
        tax
        tya
        jsr fmul                ; m = mag * depth / 16
        ldx s_frq+1
        jsr fmul                ; m * freq_hi >> 3
        lsr
        ror fm_lo
        lsr
        ror fm_lo
        lsr
        ror fm_lo
        sta et_hi
        lda fm_lo
        sta et_lo
        sei
        lda s_gen               ; a new note meanwhile: leave it alone
        cmp et_gen
        bne et_vx
        lda lfo_neg+3
        bne et_vneg
        clc
        lda s_frq
        adc et_lo
        sta SID+7
        lda s_frq+1
        adc et_hi
        sta SID+8
        jmp et_vx
et_vneg sec
        lda s_frq
        sbc et_lo
        sta SID+7
        lda s_frq+1
        sbc et_hi
        sta SID+8
et_vx   cli
et_filt lda #0                  ; cutoff = CUT + env + filter LFO, 0..255
        sta et_hi
        lda flfo
        bpl ef_p
        dec et_hi
ef_p    clc
        adc par+P_CUT
        sta et_lo
        lda et_hi
        adc #0
        sta et_hi
        lda et_lo
        clc
        adc fenv
        sta et_lo
        lda et_hi
        adc #0
        bmi ef_min
        beq ef_ok
        lda #$ff
        bne ef_st
ef_min  lda #0
        beq ef_st
ef_ok   lda et_lo
ef_st   tay
        lda fx_bits             ; filter effect: wide open
        and #FX_FILT
        beq ef_y
        ldy #$ff
ef_y    lda cut_hi,y            ; exponential curve -> 11-bit cutoff
        sta SID+$16
        lda cut_lo,y
        sta SID+$15
        lda ui_tick             ; the rest every other tick
        and #1
        bne ef_odd
        rts
ef_odd
        lda par+P_BSAW          ; waveforms: saw / pulse / triangle on-off
        asl
        ora par+P_BPUL
        asl
        ora par+P_BTRI
        tax
        lda wave_bits,x
        sta b_wave
        lda par+P_SSAW
        asl
        ora par+P_SPUL
        asl
        ora par+P_STRI
        tax
        lda wave_bits,x
        sta s_wave
        jsr route_now           ; resonance + routing
        ldx par+P_FMODE
        lda fmode_bits,x
        sta fm_bits
        ldx par+P_SMODE
        bne ef_pwm
        cmp fm_last             ; 418: the sample player writes $d418
        beq ef_act
        sta fm_last
        lda #1                  ; output table carries the filter mode bits
        sta need_out
        jmp ef_act
ef_pwm  ora #$0f
        sta SID+$18
ef_act  ldx #3                  ; activity meters fall
ef_al   lda act,x
        beq ef_an
        dec act,x
ef_an   dex
        bpl ef_al
ef_out  rts

lfo_calc                        ; X = LFO: phase, triangle * depth -> lfo_lo/hi
        ldy lfo_rp,x            ; phase += 2 ticks
        lda par,y
        tay
        clc
        lda lfo_ph_lo,x
        adc lfo_inc_lo,y
        sta lfo_ph_lo,x
        lda lfo_ph_hi,x
        adc lfo_inc_hi,y
        sta lfo_ph_hi,x
        asl                     ; triangle 0..254
        bcc lc_up
        eor #$fe
lc_up   sec
        sbc #$80                ; -128..126
        ldy #0
        bcs lc_pos
        eor #$ff
        adc #1                  ; (carry clear) -> 1..128
        iny
lc_pos  sta lfo_mag,x
        tya
        sta lfo_neg,x
        lda lfo_mag,x
        stx lc_x
        ldy lfo_dp,x
        lda par,y
        bne lc_mul
        sta lfo_lo,x            ; depth 0
        sta lfo_hi,x
        rts
lc_mul  tax
        ldy lc_x
        lda lfo_mag,y
        jsr fmul                ; mag * depth (0..1920)
        ldx lc_x
        ldy lfo_neg,x
        beq lc_st
        sta lc_hi
        lda fm_lo
        eor #$ff
        clc
        adc #1
        sta fm_lo
        lda lc_hi
        eor #$ff
        adc #0
lc_st   sta lfo_hi,x
        lda fm_lo
        sta lfo_lo,x
        rts

; --- mutes -----------------------------------------------------------------------
apply_mute                      ; effective mutes = MUTE (+ everything but drums)
        lda fx_bits
        and #FX_DRUMS
        beq am1
        lda #%1110
am1     ora par+P_MUTE
        sta mute_eff
        eor mute_old
        and mute_eff            ; newly muted
        sta am_new
        lda mute_eff
        eor mute_old
        and #2
        php
        lda mute_eff
        sta mute_old
        lda am_new
        lsr
        bcc am2
        pha
        jsr amen_silence
        pla
am2     lsr
        lsr
        bcc am3
        pha
        lda b_cw
        sta SID+4
        lda #0
        sta b_gcnt
        sta b_gcnt+1
        sta b_gate
        pla
am3     lsr
        bcc am4
        lda s_cw
        sta SID+11
        lda #0
        sta s_gcnt
        sta echo_c
        sta echo_c+1
        sta echo_c+2
        sta echo_c+3
am4     lda #1
        sta top_dirty
        plp
        beq am5
        jmp pad_apply           ; pad muted / unmuted
am5     rts

; --- parameters (safe in the IRQ) -------------------------------------------------
par_add                         ; X = parameter, A = signed delta
        sta pa_d
        lda pa_d
        bmi pa_neg
        lda par,x
        clc
        adc pa_d
        bcs pa_max
        cmp par_max,x
        bcc pa_set
        beq pa_set
pa_max  lda par_max,x
        jmp pa_set
pa_neg  lda par,x
        clc
        adc pa_d
        bcc pa_min
        cmp par_min,x
        bcs pa_set
pa_min  lda par_min,x
pa_set  cmp par,x
        beq pa_out
        sta par,x
        lda #1
        sta par_dirty
        sta top_dirty
        cpx #NPP
        bcs par_apply
        sta snd_dirty
par_apply                       ; X = parameter that changed
        cpx #P_PLVL+1
        bcs pp1
        jmp calc_vol
pp1     cpx #P_RATE
        bne pp2
        jmp upd_rate
pp2     cpx #P_BITS
        beq pp_out
        cpx #P_FMODE
        bne pp3
pp_out  lda #1
        sta need_out
pa_out  rts
pp3     cpx #P_MUTE
        bne pp4
        jmp apply_mute
pp4     cpx #P_TEMPO
        bne pp5
        jmp set_tempo
pp5     cpx #P_SMODE
        bne pp6
        jsr mode_setup
        jsr pad_apply
        lda #$ff                ; AFILT shows "--" in 418 mode
        sta par_shown+P_AFILT
        jmp pp_out
pp6     cpx #P_MIDI
        bne pp7
        jmp midi_init
pp7     rts

; --- VIS page: each outline lit while its track's gate is on, every tick ---------
vis_tick
        lda vis_on
        beq vk_out
        ldy #0
        lda vis_am              ; amen: 4 ticks per hit
        beq vk0
        dec vis_am
        ldy #3                  ; crush: cyan
        lda fx_bits
        and #FX_CRUSH
        bne vk0
        ldy #6                  ; blue, kick light blue
        lda vis_sl
        bne vk0
        ldy #14
vk0     lda mute_eff
        lsr
        bcc vk0b
        ldy #0
vk0b    sty $d021
        ldy #0
        lda act+1               ; pad: one step after the chord
        cmp #6
        bcc vk1
        ldy #4                  ; purple
vk1     lda mute_eff
        and #2
        beq vk1b
        ldy #0
vk1b    sty $d022
        ldy #0
        lda b_gate              ; bass gate
        beq vk2
        ldy vis_c2
vk2     lda mute_eff
        and #4
        beq vk2b
        ldy #0
vk2b    sty $d023
        ldy #0
        lda s_gcnt              ; synth gate
        beq vk3
        ldy vis_c3
vk3     lda mute_eff
        and #8
        beq vk3b
        ldy #0
vk3b    sty $d024
        lda playing             ; stopped: all dark
        bne vk_out
        sta $d021
        sta $d022
        sta $d023
        sta $d024
vk_out  rts

; --- performance effects + joystick, every tick ---------------------------------
fx_update
        lda #0
        sta fx_new
        lda page                ; Q E R F held on the PERFORM / VIS page
        cmp #2
        bcc fu_j
        lda kb_now+7
        and #$40
        bne fu_e
        lda #FX_ROLL
        sta fx_new
fu_e    lda kb_now+1
        and #$40
        bne fu_r
        lda fx_new
        ora #FX_CRUSH
        sta fx_new
fu_r    lda kb_now+2
        and #$02
        bne fu_f
        lda fx_new
        ora #FX_FILT
        sta fx_new
fu_f    lda kb_now+2
        and #$20
        bne fu_j
        lda fx_new
        ora #FX_DRUMS
        sta fx_new
fu_j    lda joy                 ; fire = effect chosen by FIRE
        and #$10
        beq fu_c
        ldx par+P_FIRE
        lda fire_bits,x
        ora fx_new
        sta fx_new
fu_c    lda fx_new
        cmp fx_bits
        beq fu_joy
        eor fx_bits
        sta fx_chg
        lda fx_new
        sta fx_bits
        lda #1
        sta fx_dirty
        sta roll_c
        lda fx_chg
        and #FX_CRUSH
        beq fu_c2
        jsr upd_rate
fu_c2   lda fx_chg
        and #FX_DRUMS
        beq fu_joy
        jsr apply_mute
fu_joy  lda joy                 ; stick: two parameters
        and #$0f
        bne fu_j1
        rts
fu_j1   inc joy_cnt
        lsr
        bcc fu_j2
        ldy #1
        ldx par+P_JOYUD
        jsr joy_step
fu_j2   lda joy
        and #2
        beq fu_j3
        ldy #$ff
        ldx par+P_JOYUD
        jsr joy_step
fu_j3   lda joy
        and #4
        beq fu_j4
        ldy #$ff
        ldx par+P_JOYLR
        jsr joy_step
fu_j4   lda joy
        and #8
        beq fu_jo
        ldy #1
        ldx par+P_JOYLR
        jsr joy_step
fu_jo   rts

joy_step                        ; X = parameter, Y = +1 / -1
        lda par_max,x           ; wide range (cutoff): 1 per tick, else 1 every 4 ticks
        sec
        sbc par_min,x
        cmp #32
        bcs js_big
        lda joy_cnt
        and #3
        bne js_out
js_big  tya
        jmp par_add
js_out  rts

; ===========================================================================
;  Keyboard + joystick (port 2)
; ===========================================================================
kbd_scan
        lda #$ff
        sta $dc00
        lda $dc00
        eor #$ff
        and #$1f
        sta joy
        bne ks_full
        lda #0                  ; quick: nothing pressed now and before?
        sta $dc00
        lda $dc01
        ldx #$ff
        stx $dc00
        cmp #$ff
        bne ks_full
        lda kb_any
        bne ks_full
        rts
ks_full lda $dc01               ; keys in rows the stick holds low
        sta kb_jr
        ldx #0
        lda #$fe
        sta rowmask
ks_l    lda rowmask
        sta $dc00
        lda kb_jr               ; ignore what the stick adds to every row
        eor #$ff
        ora $dc01
        cpx #5
        bcs ks_st
        tay
        lda joy
        and bitmask,x
        beq ks_st0
        lda #$ff                ; a row held by the stick: unknown
        bne ks_st
ks_st0  tya
ks_st   sta kb_now,x
        sec
        rol rowmask
        inx
        cpx #8
        bne ks_l
        lda #$ff
        sta $dc00
        ldx #7                  ; any key?
ks_any  and kb_now,x
        dex
        bpl ks_any
        eor #$ff
        sta kb_any
        lda #0                  ; modifiers
        sta kb_mod
        lda kb_now+1
        and #$80
        beq ks_sh
        lda kb_now+6
        and #$10
        bne ks_ns
ks_sh   lda #M_SHIFT
        sta kb_mod
ks_ns   lda kb_now+7
        and #$20
        bne ks_nc
        lda kb_mod
        ora #M_CBM
        sta kb_mod
ks_nc   ldx #0                  ; new presses
ks_r    lda kb_now,x
        eor #$ff
        and kb_prev,x
        beq ks_rn
        sta ks_k
        txa
        asl
        asl
        asl
        sta ks_c
ks_b    lsr ks_k
        bcc ks_bn
        lda ks_c
        cmp #K_LSH
        beq ks_bn
        cmp #K_RSH
        beq ks_bn
        cmp #K_CBM
        beq ks_bn
        cmp #K_CTRL
        beq ks_bn
        ora kb_mod
        cmp #K_F1               ; play / stop right here: works even when the
        bne ks_q                ; screen side gets no time (heavy patterns)
        txa
        pha
        jsr kg_play
        pla
        tax
        jmp ks_bn
ks_q    jsr kq_push
        sta held_key
        lda #0
        sta held_cnt
ks_bn   inc ks_c
        lda ks_k
        bne ks_b
ks_rn   lda kb_now,x
        sta kb_prev,x
        inx
        cpx #8
        bne ks_r
        lda held_key            ; auto repeat
        cmp #$ff
        beq ks_out
        and #$3f
        tay
        lsr
        lsr
        lsr
        tax
        tya
        and #7
        tay
        lda bitmask,y
        and kb_now,x
        beq ks_held
        lda #$ff
        sta held_key
        rts
ks_held lda held_key
        and #$3f
        tay
        lda key_rep,y
        beq ks_out
        inc held_cnt
        lda held_cnt
        cmp #16
        bcc ks_out
        lda #13
        sta held_cnt
        lda held_key
        jsr kq_push
ks_out  rts

kq_push                         ; A = code (kept)
        pha
        ldy kq_w
        sta kq_buf,y
        iny
        tya
        and #7
        cmp kq_r
        beq kq_full
        sta kq_w
kq_full pla
        rts
