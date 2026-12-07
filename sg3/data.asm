; ===========================================================================
;  Data: tables, texts, variables
; ===========================================================================
bitmask     !byte 1, 2, 4, 8, 16, 32, 64, 128
bits_mask   !byte $00, $80, $c0, $e0, $f0, $f8, $fc, $fe, $ff
wave_bits   !byte $00, $10, $40, $50, $20, $30, $60, $70    ; [saw*4+pulse*2+tri]: tri $10, pulse $40, saw $20
fmode_bits  !byte $10, $20, $40
fire_bits   !byte 0, FX_ROLL, FX_CRUSH, FX_FILT, FX_DRUMS
depth16     !byte 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240
lfo_rp      !byte P_BPWR, P_SPWR, P_FLFOR, P_VIBR           ; LFO rate parameters
lfo_dp      !byte P_BPWD, P_SPWD, P_FLFOD, P_VIBD           ; LFO depth parameters

; MIDI interfaces (MIDI param 1..4): Sequential, Passport, Datel, Namesoft
midi_ctl    !byte 0, $00, $08, $04, $00
midi_st     !byte 0, $02, $08, $06, $02
midi_tx     !byte 0, $01, $09, $05, $01
midi_cfg    !byte 0, $15, $15, $16, $15

; tracks
trk_main_hi !byte >AM_SL, >PD_TY, >BS_NT, >SY_NT
trk_pt_hi   !byte >AM_PT, >PD_PT, 0, 0
trk_fx_hi   !byte >AM_FX, >PD_FX, >BS_FX, >SY_FX
trk_len_hi  !byte 0, 0, >BS_LN, 0
trk_empty   !byte $ff, 0, $ff, $ff
trk_col     !byte 10, 3, 5, 14
trk_names   !scr "amenpad basssynt"
trk_short   !scr "ampdbssy"
trk_x16     !byte 0, 16, 32, 48
trk_letter  !scr "apbs"

; step fields: 0 slice, 1 pitch, 2 prob, 3 ratchet, 4 chord, 5 note, 6 length
fld_tab     !byte 0, 1, 2, 3
            !byte 4, 1, 2, $ff
            !byte 5, 6, 2, 3
            !byte 5, 2, 3, $ff
ft_kind     !byte 0, 1, 2, 3, 0, 0, 4
ft_min      !byte 0, 0, 0, 0, 1, 0, 1
ft_max      !byte 7, 24, 3, 2, 3, 95, 16
ft_big      !byte 2, 12, 1, 1, 1, 12, 4
ft_lbl      !scr "slptprrtchntln"
prob_txt    !scr " 25 50 75100"
rat_txt     !scr "  - x2 x3"
note_nm     !scr "c-c#d-d#e-f-f#g-g#a-a#b-"

page_nm     !scr "seqparprf"
pcol_base   !byte 0, PROWS, PROWS*2, PROWS*3
pcol_x      !byte 0, 10, 20, 30
ds_alt      !byte 1, 15
fx_mask     !byte FX_ROLL, FX_CRUSH, FX_FILT, FX_DRUMS
fx_names    !scr "roll    crush   filter  drums   "

scr_lo
            !byte <(SCREEN+0*40), <(SCREEN+1*40), <(SCREEN+2*40), <(SCREEN+3*40), <(SCREEN+4*40)
            !byte <(SCREEN+5*40), <(SCREEN+6*40), <(SCREEN+7*40), <(SCREEN+8*40), <(SCREEN+9*40)
            !byte <(SCREEN+10*40), <(SCREEN+11*40), <(SCREEN+12*40), <(SCREEN+13*40), <(SCREEN+14*40)
            !byte <(SCREEN+15*40), <(SCREEN+16*40), <(SCREEN+17*40), <(SCREEN+18*40), <(SCREEN+19*40)
            !byte <(SCREEN+20*40), <(SCREEN+21*40), <(SCREEN+22*40), <(SCREEN+23*40), <(SCREEN+24*40)
scr_hi
            !byte >(SCREEN+0*40), >(SCREEN+1*40), >(SCREEN+2*40), >(SCREEN+3*40), >(SCREEN+4*40)
            !byte >(SCREEN+5*40), >(SCREEN+6*40), >(SCREEN+7*40), >(SCREEN+8*40), >(SCREEN+9*40)
            !byte >(SCREEN+10*40), >(SCREEN+11*40), >(SCREEN+12*40), >(SCREEN+13*40), >(SCREEN+14*40)
            !byte >(SCREEN+15*40), >(SCREEN+16*40), >(SCREEN+17*40), >(SCREEN+18*40), >(SCREEN+19*40)
            !byte >(SCREEN+20*40), >(SCREEN+21*40), >(SCREEN+22*40), >(SCREEN+23*40), >(SCREEN+24*40)

; --- key tables: code, handler -------------------------------------------------
kt_glob
            !byte K_F3, <kg_seq, >kg_seq
            !byte K_F5, <kg_par, >kg_par
            !byte K_F7, <kg_perf, >kg_perf
            !byte K_Z, <kg_m0, >kg_m0
            !byte K_X, <kg_m1, >kg_m1
            !byte K_C, <kg_m2, >kg_m2
            !byte K_V, <kg_m3, >kg_m3
            !byte K_S|M_CBM, <kg_snap, >kg_snap
            !byte K_F7|M_SHIFT, <kg_vis, >kg_vis
            !byte K_S|M_SHIFT, <kg_dsave, >kg_dsave
            !byte K_L|M_SHIFT, <kg_dload, >kg_dload
            !byte $ff
kt_seq
            !byte K_W, <sq_up, >sq_up
            !byte K_S, <sq_dn, >sq_dn
            !byte K_A, <sq_lf, >sq_lf
            !byte K_D, <sq_rt, >sq_rt
            !byte K_SPC, <sq_tog, >sq_tog
            !byte K_DEL, <sq_del, >sq_del
            !byte K_CRH, <sq_inc, >sq_inc
            !byte K_CRH|M_SHIFT, <sq_incb, >sq_incb
            !byte K_CRV, <sq_dec, >sq_dec
            !byte K_CRV|M_SHIFT, <sq_decb, >sq_decb
            !byte K_RET, <sq_fld, >sq_fld
            !byte K_F, <sq_fld, >sq_fld
            !byte K_R, <sq_fldp, >sq_fldp
            !byte K_DOT, <sq_dot, >sq_dot
            !byte K_SLASH, <sq_sl, >sq_sl
            !byte K_1|M_CBM, <sq_d1, >sq_d1
            !byte K_2|M_CBM, <sq_d2, >sq_d2
            !byte K_3|M_CBM, <sq_d4, >sq_d4
            !byte K_4|M_CBM, <sq_d8, >sq_d8
            !byte K_5|M_CBM, <sq_lsh, >sq_lsh
            !byte K_COL, <sq_hat0, >sq_hat0
            !byte K_SEM, <sq_hat1, >sq_hat1
            !byte K_EQU, <sq_hat2, >sq_hat2
            !byte K_6|M_CBM, <sq_llg, >sq_llg
            !byte K_C|M_CBM, <sq_copy, >sq_copy
            !byte K_V|M_CBM, <sq_paste, >sq_paste
            !byte K_Q, <sq_pprev, >sq_pprev
            !byte K_E, <sq_pnext, >sq_pnext
            !byte $ff
kt_par
            !byte K_W, <pr_up, >pr_up
            !byte K_S, <pr_dn, >pr_dn
            !byte K_A, <pr_lf, >pr_lf
            !byte K_D, <pr_rt, >pr_rt
            !byte K_CRH, <pr_inc, >pr_inc
            !byte K_CRH|M_SHIFT, <pr_incb, >pr_incb
            !byte K_CRV, <pr_dec, >pr_dec
            !byte K_CRV|M_SHIFT, <pr_decb, >pr_decb
            !byte K_J, <pr_joyud, >pr_joyud
            !byte K_J|M_SHIFT, <pr_joylr, >pr_joylr
            !byte K_Q, <sq_pprev, >sq_pprev
            !byte K_E, <sq_pnext, >sq_pnext
            !byte $ff
kt_perf
            !byte K_1, <pf_s0, >pf_s0
            !byte K_2, <pf_s1, >pf_s1
            !byte K_3, <pf_s2, >pf_s2
            !byte K_4, <pf_s3, >pf_s3
            !byte K_5, <pf_s4, >pf_s4
            !byte K_6, <pf_s5, >pf_s5
            !byte K_7, <pf_s6, >pf_s6
            !byte K_8, <pf_s7, >pf_s7
            !byte K_W, <pf_up, >pf_up
            !byte K_S, <pf_dn, >pf_dn
            !byte K_A, <pf_lf, >pf_lf
            !byte K_D, <pf_rt, >pf_rt
            !byte K_CRH, <pf_inc, >pf_inc
            !byte K_CRH|M_SHIFT, <pf_incb, >pf_incb
            !byte K_CRV, <pf_dec, >pf_dec
            !byte K_CRV|M_SHIFT, <pf_decb, >pf_decb
            !byte K_SPC, <pf_end, >pf_end
            !byte K_RET, <pf_go, >pf_go
            !byte K_C|M_CBM, <pf_copy, >pf_copy
            !byte K_V|M_CBM, <pf_paste, >pf_paste
            !byte $ff
kt_vis                          ; VIS: scenes 1-8 (mutes, F1, Q E R F work everywhere)
            !byte K_1, <pf_s0, >pf_s0
            !byte K_2, <pf_s1, >pf_s1
            !byte K_3, <pf_s2, >pf_s2
            !byte K_4, <pf_s3, >pf_s3
            !byte K_5, <pf_s4, >pf_s4
            !byte K_6, <pf_s5, >pf_s5
            !byte K_7, <pf_s6, >pf_s6
            !byte K_8, <pf_s7, >pf_s7
            !byte $ff
kt_page_lo  !byte <kt_seq, <kt_par, <kt_perf, <kt_vis
kt_page_hi  !byte >kt_seq, >kt_par, >kt_perf, >kt_vis

; auto repeat: WSAD, cursor keys, DEL
key_rep     !fill 64, 0
            * = key_rep + K_CRH
            !byte 1
            * = key_rep + K_CRV
            !byte 1
            * = key_rep + K_W
            !byte 1
            * = key_rep + K_A
            !byte 1
            * = key_rep + K_S
            !byte 1
            * = key_rep + K_D
            !byte 1
            * = key_rep + 64


msg_loaded    !scr "project loaded", 0
msg_saved     !scr "project saved", 0
msg_diskerr   !scr "disk error", 0
msg_cancel    !scr "cancelled", 0
msg_empty     !scr "scene is empty", 0
msg_snap      !scr "sound + mutes saved to edit pattern", 0
msg_stopfirst !scr "stop playback first (f1)", 0
msg_dsave_q   !scr "save project to disk? return = yes", 0
msg_dload_q   !scr "load project from disk? return = yes", 0
msg_copied    !scr "track copied", 0
msg_pasted    !scr "track pasted", 0
msg_othertrk  !scr "clipboard holds another track", 0
msg_hatonly   !scr "hats: bass and synth tracks only", 0
msg_noclip    !scr "clipboard is empty", 0
msg_pcopied   !scr "pattern copied", 0
msg_ppasted   !scr "pattern pasted into edit pattern", 0
msg_joyset    !scr "joystick parameter set", 0
msg_joyonly   !scr "only sound parameters", 0

; ===========================================================================
;  Variables
; ===========================================================================
par         !fill NP, 0
par_shown   !fill NP, 0

page        !byte 0
page_new    !byte 0
playing     !byte 0
play_pat    !byte 0
edit_pat    !byte 0
need_out    !byte 0
grid_dirty  !byte 0
par_dirty   !byte 0
top_dirty   !byte 0
snd_dirty   !byte 0
pat_new     !byte 0
fx_dirty    !byte 0
ui_tick     !byte 0

; sequencer
tick        !byte 0
gstep       !byte 0
ts          !byte $ff, $ff, $ff, $ff
cur_div     !byte 1, 1, 1, 1
cur_len     !byte 16, 16, 16, 16
vis_on      !byte 0
vis_am      !byte 0
vis_sl      !byte 0
vis_c2      !byte 2
vis_c3      !byte 5
vis_bcol    !byte 2, 10             ; bass: normal / accent
ap_slice    !byte 0
b_hat       !byte 0
s_hat       !byte 0
b_cw        !byte $20               ; waveform sounding now (note: b_wave, hat: noise)
s_cw        !byte $10
hat_rel     !byte 2, 4, 7            ; hat release: short / mid / long
dr_i        !byte 0
ev_c        !fill 12, 0
ev_g        !fill 4, 0
ev_idx      !fill 4, 0
echo_c      !fill 4, 0
echo_l      !fill 4, 0
q_scene     !byte $ff
cur_scene   !byte 0
chain_pos   !byte 0
mode_scene  !byte 0
ps_x        !byte 0
pe_y        !byte 0
e_sub       !byte 0
e_lvl       !byte 0
e_cur       !byte 0
e_sp        !byte 0
e_t         !byte 0
sc_fx       !byte 0
sc_t        !byte 0
sc_sp_v     !byte 0
rseed       !byte 1, 0
mute_eff    !byte 0
mute_old    !byte 0
am_new      !byte 0
pa_d        !byte 0
m4_a        !byte 0

; amen / pad
last_amen   !byte 0
has_amen    !byte 0
last_ghost  !byte 0
roll_c      !byte 1
ap_on       !byte 0
ap_ghost    !byte 0
ap_pg       !byte 0
ap_start    !byte 0
ap_end      !byte 0
ap_incf     !byte 0
ap_inci     !byte 0
ap_adv      !byte 0
cur_pad_k   !byte 0
cur_pad_p   !byte 12
pad_on      !byte 0
amen_pg     !byte VOLPG+8
ghost_pg    !byte VOLPG+3
pad_pg      !byte VOLPG+4
cur_rate    !byte 0
act         !fill 4, 0

; voices
b_wave      !byte $20
s_wave      !byte $10
b_gate      !byte 0
b_gcnt      !byte 0, 0
b_slide     !byte 0
b_gliding   !byte 0
b_tgt       !byte 0, 0
b_frq       !byte 0, 0
tb_idx      !byte 0
tb_t        !byte 0
s_note      !byte 0
s_frq       !byte 0, 0
s_gcnt      !byte 0
fenv        !byte 0
et_lo       !byte 0
et_hi       !byte 0
fm_lo       !byte 0
fv_lo       !byte 0
gs_v        !byte 0, 0
gs_x        !byte 0, 0
vt_lo       !byte 0
vt_hi       !byte 0
flfo        !byte 0
lfo_mag     !fill 4, 0
lfo_neg     !fill 4, 0
lc_x        !byte 0
et_gen      !byte 0
s_gen       !byte 0
in_seq      !byte 0
in_eng      !byte 0
t_pend      !byte 0
lfo_ph_lo   !fill 4, 0
lfo_ph_hi   !fill 4, 0
lfo_lo      !fill 4, 0
lfo_hi      !fill 4, 0
lc_hi       !byte 0
fm_bits     !byte $10
fm_last     !byte $ff
ob_mask     !byte $ff
dv0         !byte 0
dv1         !byte 0
dv2         !byte 0

; effects, joystick, keyboard
fx_new      !byte 0
fx_bits     !byte 0
fx_chg      !byte 0
joy         !byte 0
joy_cnt     !byte 0
kb_now      !fill 8, $ff
kb_prev     !fill 8, $ff
kb_jr       !byte $ff
kb_any      !byte 0
kb_mod      !byte 0
rowmask     !byte 0
ks_k        !byte 0
ks_c        !byte 0
held_key    !byte $ff
held_cnt    !byte 0
kq_buf      !fill 8, 0
kq_r        !byte 0
kq_w        !byte 0
key         !byte 0

; gain pages
gv_g        !byte 0
gv_inc      !byte 0, 0
gv_acc      !byte 0, 0, 0
gv_m        !byte 0
gv_r8       !byte 0
gv_out      !byte 0

; disk
dk_load     !byte 0
dk_dev      !byte 8
dk_err      !byte 0
dk_pend     !byte 0

; ui
txt_col     !byte 1
cnt         !byte 0
pi_y        !byte 0
pd_v        !byte 0
pd_h        !byte 0
pb_col      !byte 0
msg_t       !byte 0
msg_lt      !byte 0
cur_t       !byte 0
cur_s       !byte 0
cur_f       !byte 0
cur_ft      !byte 0
old_t       !byte 0
old_s       !byte 0
ed_d        !byte 0
ed_v        !byte 0
ed_k        !byte 0
ed_t        !byte 0
ed_last     !byte 0, 1, 24, 60
clip_t      !byte $ff
clip_p      !byte 0
tx_dir      !byte 0
tx_k        !byte 0
tx_n        !byte 0
tx_base     !byte 0
pcol        !byte 0
prow        !byte 0
par_sel     !byte 0
pr_d        !byte 0
pr_sv       !byte 0
pr_old      !byte 0
pc_x        !byte 0
dpc_rv      !byte 0
dpa_x       !byte 0
pv_v        !byte 0
pv_t        !byte 0
sg_s        !byte 0
pc_sc       !byte 0
pc_sl       !byte 0
pf_tick     !byte 0
dg_t        !byte 0
dr_t        !byte 0
dr_s        !byte 0
dc_t        !byte 0
dc_s        !byte 0
dc_v        !byte 0
dc_fx       !byte 0
dc_base     !byte 0
dc_c1       !byte 0
dc_c2       !byte 0
dc_col      !byte 0
dc_k        !byte 0
dc_rv       !byte 0
ph_old      !byte $ff, $ff, $ff, $ff
up_new      !byte 0
up_x        !byte 0
di_y        !byte 0
di_f        !byte 0
di_ft       !byte 0
di_v        !byte 0
ds_s        !byte 0
ds_i        !byte 0
ds_v        !byte 0
ds_m        !byte 0
ds_rv       !byte 0
ds_end      !byte 0
dt_t        !byte 0
dt_a        !byte 0
dt_ph       !byte 0
dt_base     !byte 0
dt_s        !byte 0
dt_y        !byte 0
dj_p        !byte 0
dj_ch       !byte 0
scn_dirty   !byte 0
mg_dirty    !byte 0
trk_dirty   !byte 0
insp_dirty  !byte 0
pf_act      !fill 4, $fe
pf_mute     !fill 4, $fe
pf_ph       !fill 4, $ff
pj_sig      !fill 6, $fe
pf_fx       !byte $fe
df_x        !byte 0
