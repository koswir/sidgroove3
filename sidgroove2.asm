; ===========================================================================
;  SIDGROOVE AMEN v0.2 - groovebox na C64 (PAL, SID 8580/6581)
;
;  4 sciezki x 16 krokow, kazda z wlasnym dzielnikiem zegara (/1 /2 /4 /8):
;    AMEN  - plastry breaka (8 kHz, 8 bit), na kroku: plaster, wysokosc, ghost
;    PAD   - petle padow (4 kHz), na kroku: pad + wysokosc akordu albo STOP
;    BASS  - glos 1: nuta, dlugosc, akcent, slide, filtr z obwiednia
;    SYNTH - glos 2: nuta, PWM z LFO, echo (powtorzenia na tym samym glosie)
;  Sample: glos 3 + NMI z CIA2 (8 kHz). Tempo: przerwanie z CIA1, 24 PPQN.
;  KERNAL i BASIC wylaczone ($01 = $35), wlasna obsluga klawiatury.
;
;  ACME:   acme sidgroove2.asm   ->  sidgroove2.prg
;  albo:   python3 tools/gen_data.py && python3 tools/asm6502.py sidgroove2.asm sidgroove2.prg
; ===========================================================================

        !cpu 6502
        !to "sidgroove2.prg", cbm

SID     = $d400
SCREEN  = $0400
COLRAM  = $d800
NMI_ZP  = $10                   ; kod odtwarzacza w stronie zerowej
OUT_MAX = 20                    ; miejsce na wariant wyjscia w NMI

; --- zero page (KERNAL wylaczony, cala strona zerowa jest nasza) -----------
irq_ptr  = $02                  ; wskazniki dla przerwania
m_ptr    = $06                  ; ekran (petla glowna)
m_col    = $08                  ; kolor (petla glowna)
m_str    = $0a                  ; tekst (petla glowna)

; --- uklad ekranu -------------------------------------------------------------
GRID_ROW = 3
GRID_COL = 8
INSP_ROW = 8
PAR_ROW  = 11
NUMPAR   = 28

; --- kody klawiszy (wiersz*8 + kolumna matrycy) -----------------------------
KC_CRSR_R = 2
KC_F1     = 4
KC_F3     = 5
KC_F5     = 6
KC_CRSR_D = 7
KC_LSHIFT = 15
KC_RSHIFT = 52

; ===========================================================================
        * = $0801
        !word basic_next
        !word 2026
        !byte $9e, $32, $30, $36, $31, 0        ; SYS 2061
basic_next
        !word 0

; ===========================================================================
;  Start
; ===========================================================================
start
        sei
        cld
        ldx #$ff
        txs
        lda #$35                ; RAM + I/O, bez BASIC i KERNAL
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
        lda #<irq
        sta $fffe
        lda #>irq
        sta $ffff
        lda #<nmi_c
        sta $fffa
        lda #0
        sta $fffb

        ldx #0                  ; kod NMI -> strona zerowa
cp_nmi
        lda nmi_src,x
        sta NMI_ZP,x
        inx
        cpx #nmi_src_end-nmi_src
        bne cp_nmi

        jsr sid_init
        jsr mode_setup
        jsr out_rebuild
        jsr out_idle
        jsr set_tempo
        jsr set_rate
        jsr draw_static
        jsr draw_grid
        jsr draw_insp
        jsr draw_params
        jsr draw_status

        lda #$ff                ; klawiatura: port A wyjscie, B wejscie
        sta $dc02
        lda #$00
        sta $dc03
        lda #%00010001          ; CIA1 timer A: zaladuj i start, ciagly
        sta $dc0e
        lda #$81
        sta $dc0d
        lda #%00010001          ; CIA2 timer A (NMI wlaczane dopiero przy PLAY)
        sta $dd0e
        cli

; ===========================================================================
;  Petla glowna: klawisze, odswiezanie ekranu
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
        lda grid_dirty
        beq mn2
        lda #0
        sta grid_dirty
        jsr draw_grid
        jsr draw_insp
mn2
        lda par_dirty
        beq mn3
        lda #0
        sta par_dirty
        jsr draw_params
        jsr draw_status
mn3
        jsr update_playheads
        jmp main

; ===========================================================================
;  Odtwarzacz sampli (NMI, 8 kHz) - kopiowany do strony zerowej.
;  Pad gra z 4 kHz: nmi_a przesuwa wskaznik padu, nmi_b czyta probke (na zmiane),
;  nmi_c - bez padu. Kazdy konczy sie wspolna czescia amena (a_adv).
;  Wskazniki 8.8 siedza w operandach instrukcji (kod samomodyfikujacy).
;  a_adv: "jmp a_slow" (amen z pitchem) albo "bit a_slow" (pitch 0: szybki krok
;  calkowity) - zmienia sie tylko 1 bajt, wiec zmiana jest bezpieczna w locie.
;  out_slot: wariant wyjscia (D418 / PWM / PWDC) kopiowany przy zmianie trybu.
; ===========================================================================
nmi_src
        !pseudopc NMI_ZP {
nmi_a                           ; pad: przesuniecie wskaznika
        bit $dd0d               ; potwierdzenie od razu: spoznione NMI zagniezdzi sie
        pha                     ; zamiast przepasc (stos = bezpieczne zagniezdzenie)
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
p_ok    jmp a_adv
nmi_b                           ; pad: odczyt probki
        bit $dd0d               ; potwierdzenie od razu: spoznione NMI zagniezdzi sie
        pha                     ; zamiast przepasc (stos = bezpieczne zagniezdzenie)
        txa
        pha
b_swap  lda #<nmi_a
        sta $fffa
p_rd    ldx $4000
p_vol   lda voltab,x
        sta mix_p+1
a_adv   !byte $2c, <a_slow, >a_slow      ; bit / jmp a_slow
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
a_vol   lda voltab,x
        clc
mix_p   adc #$00
        bvc mx_ok
        bpl mx_neg              ; przepelnienie: wynik ujemny -> byl dodatni
        lda #$7f
        bne mx_ok
mx_neg  lda #$80
mx_ok   tax
out_slot
        !fill OUT_MAX, $ea
nmi_c                           ; bez padu
        bit $dd0d               ; potwierdzenie od razu: spoznione NMI zagniezdzi sie
        pha                     ; zamiast przepasc (stos = bezpieczne zagniezdzenie)
        txa
        pha
        jmp a_adv
nmi_end
        }
nmi_src_end

amen_stop                       ; koniec plastra: stoj na stronie ciszy
        lda #SILENCE_PAGE
        sta a_rd+2
        lda #0
        sta a_rd+1
        sta a_incf+1
        sta a_inci+1
        lda #$4c                ; wolna sciezka z przyrostem 0: stoi w miejscu
        sta a_adv
        lda #$ff
        sta a_end+1
        jmp a_ok

; --- warianty wyjscia (X = miks ze znakiem), kopiowane do out_slot -----------
out_v_d418                      ; 4 bit przez glosnosc, glos 3 = staly poziom
        lda outtab,x
        sta $d418
        pla
        tax
        pla
        rti
out_v_pwm                       ; PWM: restart oscylatora glosu 3 co probke
        lda outtab,x
        sta $d410
        lda #$49
        sta $d412
        lda #$41
        sta $d412
        pla
        tax
        pla
        rti
out_v_pwdc                      ; szerokosc impulsu (gorne 4 bity) na zamrozonym glosie 3
        lda outtab,x
        sta $d411
        pla
        tax
        pla
        rti
out_v_end

; ===========================================================================
;  IRQ (CIA1, 6 tykniec na krok): sekwencer, silnik, klawiatura
; ===========================================================================
irq
        pha
        txa
        pha
        tya
        pha
        lda $dc0d
        lda playing
        beq irq_eng
        jsr seq_tick
irq_eng
        jsr engine_tick
        jsr kbd_scan
        pla
        tay
        pla
        tax
        pla
        rti

seq_tick
        inc tick
        lda tick
        cmp #12
        bcc sq1
        lda #0
        sta tick
sq1
        lda tick
        bne sq_odd
        jmp do_step
sq_odd
        lda swing
        clc
        adc #6
        cmp tick
        bne sq_out
        jmp do_step
sq_out
        rts

; --- krok: kazda sciezka idzie dalej, jesli abs jest wielokrotnoscia dzielnika
do_step
        inc abs
        ldx #0
ds_l
        lda div,x
        sec
        sbc #1
        and abs
        bne ds_no
        lda ts,x
        clc
        adc #1
        and #15
        sta ts,x
        lda #1
        bne ds_st
ds_no
        lda #0
ds_st
        sta go,x
        inx
        cpx #4
        bne ds_l
        lda go+0
        beq ds_1
        ldx ts+0
        jsr trig_amen
ds_1
        lda go+1
        beq ds_2
        ldx ts+1
        jsr trig_pad
ds_2
        lda go+2
        beq ds_3
        ldx ts+2
        jsr trig_bass
ds_3
        lda go+3
        beq ds_echo
        ldx ts+3
        lda sy_note,x
        beq ds_echo
        jmp trig_syn
ds_echo
        jmp check_echo

; --- AMEN --------------------------------------------------------------------
trig_amen                       ; X = krok
        lda am_on,x
        bne ta_go
        rts
ta_go
        lda am_ghost,x
        beq ta_full
        ldy avol
        lda ghost_lvl,y
        jmp ta_lv
ta_full
        lda avol
ta_lv
        clc
        adc #>voltab
        sta tmpv
        lda rate
        asl
        asl
        asl
        asl
        asl
        ora am_pitch,x          ; wysokosc zapisana jako 0..24
        tay
        lda am_slice,x
        tax
        lda #$ff                ; zadnego konca w trakcie zmiany
        sta a_end+1
        lda tmpv
        sta a_vol+2
        lda amen_inc_f,y
        sta a_incf+1
        lda amen_inc_i,y
        sta a_inci+1
        cmp #1                  ; przyrost dokladnie 1.0 -> szybka sciezka
        bne ta_slow
        lda amen_inc_f,y
        bne ta_slow
        lda #$2c
        bne ta_adv
ta_slow
        lda #$4c
ta_adv
        sta a_adv
        lda #0
        sta a_frac+1
        sta a_rd+1
        lda slice_start,x
        sta a_rd+2
        lda slice_end,x
        sta a_end+1
        rts

amen_silence
        lda #$ff
        sta a_end+1
        lda #$4c
        sta a_adv
        lda #0
        sta a_incf+1
        sta a_inci+1
        sta a_rd+1
        lda #SILENCE_PAGE
        sta a_rd+2
        rts

; --- PAD -----------------------------------------------------------------------
trig_pad                        ; X = krok
        lda pd_type,x
        bne tp_go
        rts
tp_go
        cmp #$ff
        beq tp_stop
        sec
        sbc #1
        sta cur_pad_k
        lda pd_pitch,x
        sta cur_pad_p
        lda #1
        sta pad_on
        jmp pad_apply
tp_stop
        lda #0
        sta pad_on
        ; dalej pad_apply

pad_apply                       ; z IRQ albo z sei w petli glownej
        lda #$ff
        sta p_end+1
        lda pad_on
        beq pa_off
        lda smode
        cmp #1                  ; PWM: za malo czasu procesora na pad
        beq pa_off
        lda pvol
        beq pa_off
        lda cur_pad_k
        asl
        clc
        adc #>pad0_inc_f
        sta irq_ptr+1
        lda #0
        sta irq_ptr
        lda rate
        asl
        asl
        asl
        asl
        asl
        ora cur_pad_p
        tay
        lda (irq_ptr),y
        sta p_incf+1
        inc irq_ptr+1
        lda (irq_ptr),y
        sta p_inci+1
        lda pvol
        clc
        adc #>voltab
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
        lda #<nmi_b             ; lancuch A -> B -> A ...
        sta a_swap+1
        lda #<nmi_a
        sta b_swap+1
        lda $fffa
        cmp #<nmi_c
        bne pa_on
        lda #<nmi_a
        sta $fffa
pa_on
        rts
pa_off
        lda #<nmi_c             ; A/B przejda na C w ciagu 2 przerwan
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

; --- BASS (glos 1) -------------------------------------------------------------
trig_bass                       ; X = krok
        lda bs_note,x
        bne tb_go
        rts
tb_go
        stx itmpx
        tay
        lda freq_lo,y
        sta b_tgt
        lda freq_hi,y
        sta b_tgt+1
        lda b_slide             ; poprzednia nuta miala slide i bramka trwa?
        beq tb_new
        lda b_gate_on
        beq tb_new
        lda #1
        sta b_gliding
        jmp tb_com
tb_new
        lda #0
        sta b_gliding
        lda b_tgt
        sta b_frq
        sta SID+0
        lda b_tgt+1
        sta b_frq+1
        sta SID+1
        lda bdec
        sta SID+5
        lda bsus
        asl
        asl
        asl
        asl
        ora brel
        sta SID+6
        ldy bwave
        lda bwave_ctrl,y
        sta SID+4
        ora #1
        sta SID+4
        lda #1
        sta b_gate_on
tb_com
        ldx itmpx
        lda benv                ; obwiednia filtra (akcent: +50%)
        ldy bs_flags,x
        sty itmp
        lsr itmp
        bcc tb_env
        lsr
        clc
        adc benv
        bcc tb_env
        lda #$ff
tb_env
        sta fenv
        lda bs_flags,x
        and #2
        sta b_slide
        lda bs_len,x            ; bramka = ((dl-1)*6 + bgate [+6 przy slide]) * dzielnik
        sec
        sbc #1
        sta itmp
        asl
        clc
        adc itmp
        asl
        clc
        adc bgate
        ldy b_slide
        beq tb_ns
        clc
        adc #6
tb_ns
        sta b_gcnt
        lda #0
        sta b_gcnt+1
        ldy div+2
tb_mul
        cpy #1
        beq tb_out
        asl b_gcnt
        rol b_gcnt+1
        tya
        lsr
        tay
        jmp tb_mul
tb_out
        rts

; --- SYNTH (glos 2) + echo ----------------------------------------------------
trig_syn                        ; X = krok
        lda sy_note,x
        sta s_note
        lda sdec
        sta s_ad
        lda ssus
        sta e_cur
        asl
        asl
        asl
        asl
        ora srel
        sta s_sr
        jsr syn_play
        ldy #0                  ; zaplanuj echa
        lda abs
        sta e_at
tsy_l
        cpy echon
        bcs tsy_clr
        lda echot               ; odstep * dzielnik synthu
        ldx div+3
tsy_m
        cpx #1
        beq tsy_m2
        asl
        pha
        txa
        lsr
        tax
        pla
        jmp tsy_m
tsy_m2
        clc
        adc e_at
        sta e_at
        sta echo_at,y
        lda e_cur               ; poziom *= wygaszanie/16
        ldx echof
        jsr mul4x4
        bne tsy_lv
        lda #1
tsy_lv
        sta e_cur
        sta echo_lvl,y
        lda #1
        sta echo_act,y
        iny
        cpy #4
        bne tsy_l
        rts
tsy_clr
        lda #0
        sta echo_act,y
        iny
        cpy #4
        bne tsy_clr
        rts

check_echo
        ldy #0
ce_l
        lda echo_act,y
        beq ce_n
        lda echo_at,y
        cmp abs
        bne ce_n
        lda #0
        sta echo_act,y
        sta s_ad
        lda echo_lvl,y
        asl
        asl
        asl
        asl
        ora srel
        sta s_sr
        jmp syn_play
ce_n
        iny
        cpy #4
        bne ce_l
        rts

syn_play                        ; s_note, s_ad, s_sr
        ldy s_note
        lda freq_lo,y
        sta SID+7
        lda freq_hi,y
        sta SID+8
        lda s_ad
        sta SID+12
        lda s_sr
        sta SID+13
        ldy swave
        lda swave_ctrl,y
        sta SID+11
        ora #1
        sta SID+11
        lda #7                  ; bramka 7 tykniec * dzielnik
        ldy div+3
sp_m
        cpy #1
        beq sp_m2
        asl
        pha
        tya
        lsr
        tay
        pla
        jmp sp_m
sp_m2
        sta s_gcnt
        rts

; A = a (0..15), X = b (0..15) -> A = a*b/16, Z ustawione
mul4x4
        sta tmp_m
        lda #0
        cpx #0
        beq mm_out
mm_l
        clc
        adc tmp_m
        dex
        bne mm_l
mm_out
        lsr
        lsr
        lsr
        lsr
        rts

; --- silnik: co tykniecie ------------------------------------------------------
engine_tick
        lda b_gcnt              ; bramka basu
        ora b_gcnt+1
        beq et_gl
        lda b_gcnt
        bne et_b1
        dec b_gcnt+1
et_b1
        dec b_gcnt
        lda b_gcnt
        ora b_gcnt+1
        bne et_gl
        ldy bwave
        lda bwave_ctrl,y
        sta SID+4
        lda #0
        sta b_gate_on
et_gl
        lda b_gliding           ; slide: f += (cel - f) / 4
        beq et_syn
        sec
        lda b_tgt
        sbc b_frq
        sta tmp_lo
        lda b_tgt+1
        sbc b_frq+1
        sta tmp_hi
        cmp #$80
        ror tmp_hi
        ror tmp_lo
        lda tmp_hi
        cmp #$80
        ror tmp_hi
        ror tmp_lo
        lda tmp_hi              ; |roznica| < 4 -> koniec
        bne et_g0
        lda tmp_lo
        beq et_snap
        bne et_gadd
et_g0
        cmp #$ff
        bne et_gadd
        lda tmp_lo
        cmp #$ff
        bne et_gadd
et_snap
        lda b_tgt
        sta b_frq
        lda b_tgt+1
        sta b_frq+1
        lda #0
        sta b_gliding
        jmp et_gw
et_gadd
        clc
        lda b_frq
        adc tmp_lo
        sta b_frq
        lda b_frq+1
        adc tmp_hi
        sta b_frq+1
et_gw
        lda b_frq
        sta SID+0
        lda b_frq+1
        sta SID+1
et_syn
        lda s_gcnt              ; bramka synthu
        beq et_lfo
        dec s_gcnt
        bne et_lfo
        ldy swave
        lda swave_ctrl,y
        sta SID+11
et_lfo
        ldy lfosp               ; LFO trojkatne -> szerokosc impulsu glosu 2
        clc
        lda lfo_ph
        adc lfo_inc_lo,y
        sta lfo_ph
        lda lfo_ph+1
        adc lfo_inc_hi,y
        sta lfo_ph+1
        asl
        bcc et_up
        eor #$fe
et_up
        sec
        sbc #$80                ; tri: -128..126
        sta tmp_lo
        lda #0
        bit tmp_lo
        bpl et_pos
        lda #$ff
et_pos
        sta tmp_hi              ; tri 16-bit ze znakiem
        lda #0
        sta acc_lo
        sta acc_hi
        lda lfodp
        sta itmp
        ldx #4
et_ml
        lsr itmp
        bcc et_ms
        clc
        lda acc_lo
        adc tmp_lo
        sta acc_lo
        lda acc_hi
        adc tmp_hi
        sta acc_hi
et_ms
        asl tmp_lo
        rol tmp_hi
        dex
        bne et_ml
        clc
        lda acc_lo
        sta SID+9
        lda acc_hi
        adc #$08                ; 2048 + tri*glebokosc
        and #$0f
        sta SID+10
        ; filtr: cutoff + obwiednia basu
        lda cutoff
        clc
        adc fenv
        bcc et_c
        lda #$ff
et_c
        sta SID+$16
        lda #0
        sta SID+$15
        lda fenv
        lsr
        lsr
        sta itmp
        lda fenv
        sec
        sbc itmp
        cmp #4
        bcs et_fe
        lda #0
et_fe
        sta fenv
        lda res                 ; rezonans + routing
        asl
        asl
        asl
        asl
        sta itmp
        lda bfilt
        beq et_r1
        lda #1
et_r1
        ora itmp
        sta itmp
        lda sfilt
        beq et_r2
        lda #2
        ora itmp
        sta itmp
et_r2
        lda smode               ; glos 3 przez filtr tylko w trybach PW
        beq et_r3
        lda afilt
        beq et_r3
        lda #4
        ora itmp
        sta itmp
et_r3
        lda itmp
        sta SID+$17
        lda smode
        beq et_out              ; D418: glosnosc nalezy do NMI
        ldy fmode
        lda fmode_bits,y
        ora #$0f
        sta SID+$18
et_out
        rts

; --- klawiatura ---------------------------------------------------------------
kbd_scan
        lda #0                  ; szybko: nic nie wcisniete teraz i poprzednio?
        sta $dc00
        lda $dc01
        tax
        lda #$ff
        sta $dc00
        cpx #$ff
        bne ks_full
        lda kb_any
        bne ks_full
        rts
ks_full
        stx kb_any
        inc kb_any              ; $ff -> 0 (nic), inaczej != 0
        ldx #0
        lda #$fe
        sta rowmask
ks_l
        lda rowmask
        sta $dc00
        lda $dc01
        sta kb_now,x
        sec
        rol rowmask
        inx
        cpx #8
        bne ks_l
        lda #$ff
        sta $dc00
        lda #0                  ; shift
        sta kb_shift
        lda kb_now+1
        and #$80
        beq ks_sh
        lda kb_now+6
        and #$10
        bne ks_ns
ks_sh
        lda #$80
        sta kb_shift
ks_ns
        ldx #0                  ; nowe wcisniecia
ks_r
        lda kb_now,x
        eor #$ff
        and kb_prev,x
        beq ks_rn
        sta tmpk
        txa
        asl
        asl
        asl
        sta tmpc
ks_b
        lsr tmpk
        bcc ks_bn
        lda tmpc
        cmp #KC_LSHIFT
        beq ks_bn
        cmp #KC_RSHIFT
        beq ks_bn
        ora kb_shift
        jsr kq_push
        sta held_key
        lda #0
        sta held_cnt
ks_bn
        inc tmpc
        lda tmpk
        bne ks_b
ks_rn
        lda kb_now,x
        sta kb_prev,x
        inx
        cpx #8
        bne ks_r
        ; autorepeat
        lda held_key
        bmi ks_hs               ; z shiftem tez powtarzamy (kursor w lewo/gore)
        jmp ks_h
ks_hs
        cmp #$ff
        bne ks_h
        rts
ks_h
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
        lda #$ff                ; puszczony
        sta held_key
        rts
ks_held
        lda held_key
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
ks_out
        rts

kq_push                         ; A = kod (zachowany)
        pha
        ldy kq_w
        sta kq_buf,y
        iny
        tya
        and #7
        cmp kq_r
        beq kq_full
        sta kq_w
kq_full
        pla
        rts

; ===========================================================================
;  Obsluga klawiszy (petla glowna)
; ===========================================================================
key_process
        lda kq_r
        cmp kq_w
        bne kp_go
        rts
kp_go
        tay
        lda kq_buf,y
        sta key
        iny
        tya
        and #7
        sta kq_r
        lda key
        and #$3f
        tay
        lda key_act,y
        beq kp_out
        tay
        lda act_hi,y
        pha
        lda act_lo,y
        pha
kp_out
        rts

; indeks komorki: X = krok, Y = sciezka
act_right
        lda key
        bmi act_left
        lda cur_s
        clc
        adc #1
        and #15
        sta cur_s
        jmp mark_grid
act_left
        lda cur_s
        sec
        sbc #1
        and #15
        sta cur_s
        jmp mark_grid
act_down
        lda key
        bmi act_up
        lda cur_t
        cmp #3
        beq ad_o
        inc cur_t
ad_o
        jmp mark_grid
act_up
        lda cur_t
        beq ad_o
        dec cur_t
        jmp mark_grid

mark_grid
        lda #1
        sta grid_dirty
        rts

act_toggle
        ldx cur_s
        lda cur_t
        bne at_1
        lda am_on,x             ; AMEN
        beq at_0on
        lda am_slice,x
        sta mm_slice
        lda am_pitch,x
        sta mm_apitch
        lda am_ghost,x
        sta mm_ghost
        lda #0
        sta am_on,x
        jmp mark_grid
at_0on
        lda #1
        sta am_on,x
        lda mm_slice
        sta am_slice,x
        lda mm_apitch
        sta am_pitch,x
        lda mm_ghost
        sta am_ghost,x
        jmp mark_grid
at_1
        cmp #1
        bne at_2
        lda pd_type,x           ; PAD
        beq at_1on
        cmp #$ff
        beq at_1clr
        sta mm_ptype
        lda pd_pitch,x
        sta mm_ppitch
at_1clr
        lda #0
        sta pd_type,x
        jmp mark_grid
at_1on
        lda mm_ptype
        sta pd_type,x
        lda mm_ppitch
        sta pd_pitch,x
        jmp mark_grid
at_2
        cmp #2
        bne at_3
        lda bs_note,x           ; BASS
        beq at_2on
        sta mm_bnote
        lda bs_len,x
        sta mm_blen
        lda bs_flags,x
        sta mm_bflags
        lda #0
        sta bs_note,x
        jmp mark_grid
at_2on
        lda mm_bnote
        sta bs_note,x
        lda mm_blen
        sta bs_len,x
        lda mm_bflags
        sta bs_flags,x
        jmp mark_grid
at_3
        lda sy_note,x           ; SYNTH
        beq at_3on
        sta mm_snote
        lda #0
        sta sy_note,x
        jmp mark_grid
at_3on
        lda mm_snote
        sta sy_note,x
        jmp mark_grid

act_plus
        lda #1
        bne act_delta
act_minus
        lda #$ff
        bne act_delta
act_octup
        lda #12
        bne act_delta
act_octdn
        lda #$f4
act_delta
        sta delta
        ldx cur_s
        lda cur_t
        bne ad_1
        lda am_on,x             ; wysokosc plastra 0..24
        beq ad_out
        lda am_pitch,x
        jsr clamp_pitch
        sta am_pitch,x
        sta mm_apitch
        jmp mark_grid
ad_1
        cmp #1
        bne ad_2
        lda pd_type,x
        beq ad_out
        cmp #$ff
        beq ad_out
        lda pd_pitch,x
        jsr clamp_pitch
        sta pd_pitch,x
        sta mm_ppitch
        jmp mark_grid
ad_2
        cmp #2
        bne ad_3
        lda bs_note,x
        beq ad_out
        ldy #12
        sty lo_lim
        ldy #72
        sty hi_lim
        jsr clamp_note
        sta bs_note,x
        sta mm_bnote
        jmp mark_grid
ad_3
        lda sy_note,x
        beq ad_out
        ldy #24
        sty lo_lim
        ldy #84
        sty hi_lim
        jsr clamp_note
        sta sy_note,x
        sta mm_snote
        jmp mark_grid
ad_out
        rts

clamp_pitch                     ; A = 0..24, + delta, przyciete
        clc
        adc delta
        bmi cp_lo
        cmp #25
        bcc cp_ok
        lda #24
cp_ok
        rts
cp_lo
        lda #0
        rts
clamp_note                      ; A = nuta + delta, przycieta do lo_lim..hi_lim
        clc
        adc delta
        bmi cn_lo
        cmp lo_lim
        bcc cn_lo
        cmp hi_lim
        bcc cn_ok
        beq cn_ok
        lda hi_lim
cn_ok
        rts
cn_lo
        lda lo_lim
        rts

act_kprev
        lda #$ff
        bne act_kind
act_knext
        lda #1
act_kind
        sta delta
        ldx cur_s
        lda cur_t
        bne ak_1
        lda am_on,x
        beq ak_out
        lda am_slice,x
        clc
        adc delta
        and #7
        sta am_slice,x
        sta mm_slice
        jmp mark_grid
ak_1
        cmp #1
        bne ak_out
        lda pd_type,x
        beq ak_out
        cmp #$ff
        beq ak_out
        clc
        adc delta
        bne ak_n0
        lda #NUM_PADS
ak_n0
        cmp #NUM_PADS+1
        bcc ak_n1
        lda #1
ak_n1
        sta pd_type,x
        sta mm_ptype
        jmp mark_grid
ak_out
        rts

act_ghost
        lda cur_t
        bne ag_o
        ldx cur_s
        lda am_on,x
        beq ag_o
        lda am_ghost,x
        eor #1
        sta am_ghost,x
        sta mm_ghost
        jmp mark_grid
ag_o
        rts

act_accent
        lda #1
        bne act_bflag
act_slide
        lda #2
act_bflag
        sta tmp
        lda cur_t
        cmp #2
        bne ab_o
        ldx cur_s
        lda bs_note,x
        beq ab_o
        lda bs_flags,x
        eor tmp
        sta bs_flags,x
        sta mm_bflags
        jmp mark_grid
ab_o
        rts

act_lenm
        lda #$ff
        bne act_len
act_lenp
        lda #1
act_len
        sta delta
        lda cur_t
        cmp #2
        bne al_o
        ldx cur_s
        lda bs_note,x
        beq al_o
        lda bs_len,x
        clc
        adc delta
        beq al_o
        cmp #17
        bcs al_o
        sta bs_len,x
        sta mm_blen
        jmp mark_grid
al_o
        rts

act_padstop
        lda cur_t
        cmp #1
        bne aps_o
        ldx cur_s
        lda pd_type,x
        cmp #$ff
        beq aps_clr
        lda #$ff
        sta pd_type,x
        jmp mark_grid
aps_clr
        lda #0
        sta pd_type,x
        jmp mark_grid
aps_o
        rts

act_div                         ; klawisze 1-4
        lda key
        and #$3f
        ldx #0
adv_f
        cmp div_keys,x
        beq adv_g
        inx
        cpx #4
        bne adv_f
        rts
adv_g
        lda div,x
        asl
        cmp #16
        bcc adv_s
        lda #1
adv_s
        sta div,x
        jmp mark_grid

act_play
        sei
        lda playing
        bne apl_stop
        lda #11
        sta tick
        lda #$ff
        sta abs
        sta ts+0
        sta ts+1
        sta ts+2
        sta ts+3
        lda #0
        sta echo_act+0
        sta echo_act+1
        sta echo_act+2
        sta echo_act+3
        lda #1
        sta playing
        jsr mode_setup          ; glos 3 + wlaczenie NMI
        cli
        lda #1
        sta par_dirty
        rts
apl_stop
        lda #0
        sta playing
        sta b_gcnt
        sta b_gcnt+1
        sta s_gcnt
        sta b_gliding
        sta pad_on
        ldy bwave
        lda bwave_ctrl,y
        sta SID+4
        ldy swave
        lda swave_ctrl,y
        sta SID+11
        jsr amen_silence
        jsr pad_apply
        lda #$01                ; NMI stop: caly czas procesora dla ekranu
        sta $dd0d
        jsr out_idle
        cli
        lda #1
        sta par_dirty
        sta grid_dirty
        rts

act_pprev
        lda par_sel
        bne app1
        lda #NUMPAR
app1
        sec
        sbc #1
        sta par_sel
        jmp mark_par
act_pnext
        lda par_sel
        clc
        adc #1
        cmp #NUMPAR
        bcc apn1
        lda #0
apn1
        sta par_sel
mark_par
        lda #1
        sta par_dirty
        rts

act_vdec
        lda #$ff
        bne act_val
act_vinc
        lda #1
act_val
        sta delta
        ldx par_sel
        lda par_var_lo,x
        sta m_str
        lda par_var_hi,x
        sta m_str+1
        ldy #0
        lda delta
        bmi av_dn
        lda (m_str),y           ; w gore
        clc
        adc par_step,x
        bcs av_max
        cmp par_max,x
        bcc av_set
        beq av_set
av_max
        lda par_max,x
        jmp av_set
av_dn
        lda (m_str),y
        sec
        sbc par_step,x
        bcc av_min
        cmp par_min,x
        bcs av_set
av_min
        lda par_min,x
av_set
        sta (m_str),y
        lda #1
        sta par_dirty
        lda par_apply,x
        beq av_out
        cmp #1
        bne av_2
        jmp set_tempo
av_2
        cmp #2
        bne av_3
        jsr set_rate
        sei
        jsr pad_apply
        cli
        rts
av_3
        cmp #3
        bne av_4
        lda #1
        sta need_out
        rts
av_4
        cmp #4                  ; tryb sampli
        bne av_5
        sei
        jsr mode_setup
        jsr pad_apply
        cli
        lda #1
        sta need_out
        rts
av_5
        cmp #5                  ; glosnosc padu
        bne av_out
        sei
        jsr pad_apply
        cli
av_out
        rts

; ===========================================================================
;  Ustawienia sprzetu
; ===========================================================================
sid_init
        ldx #$18
        lda #0
si_l
        sta SID,x
        dex
        bpl si_l
        lda #$08                ; szerokosc impulsu glosow 1 i 2 = 50%
        sta SID+3
        sta SID+10
        lda #$1f
        sta SID+$18
        rts

mode_setup                      ; glos 3 + wariant wyjscia wg trybu sampli
        lda #$01                ; NMI na chwile wylaczone
        sta $dd0d
        lda #$00
        sta SID+$13
        sta SID+$11
        lda #$f0
        sta SID+$14
        lda #$49                ; puls + test + bramka: staly poziom
        sta SID+$12
        lda smode
        cmp #1
        bne ms_nopwm
        lda #$41                ; PWM: oscylator chodzi, restart co probke
        sta SID+$12
        jsr set_rate
ms_nopwm
        ldx smode
        lda outv_lo,x
        sta m_str
        lda outv_hi,x
        sta m_str+1
        ldy #OUT_MAX-1
ms_cp
        lda (m_str),y
        sta out_slot,y
        dey
        bpl ms_cp
        lda $dd0d
        lda playing
        beq ms_out
        lda #$81
        sta $dd0d
ms_out
        rts

out_idle                        ; wyjscie w spoczynku (NMI wylaczone)
        lda #$49                ; glos 3 zamrozony
        sta SID+$12
        ldx #$80
        lda outtab,x
        ldy smode
        bne oi_1
        sta $d418
        rts
oi_1
        cpy #1
        bne oi_2
        sta $d410
        rts
oi_2
        sta $d411
        rts

; tablica wyjscia: indeks = miks ze znakiem (0..255)
;   D418: (v >> 4) | bity filtra,  PWM: v (szerokosc 0..255 przy f = 2^20/T),
;   PWDC: v >> 4 do $D411
out_rebuild
        ldy bits
        lda bits_mask,y
        sta tmpm
        ldy fmode
        lda fmode_bits,y
        sta tmp
        ldx #0
orb_l
        txa
        eor #$80
        and tmpm
        tay
        lda smode
        beq orb_418
        cmp #1
        beq orb_pwm
        tya                     ; PWDC: gorne 4 bity szerokosci
        lsr
        lsr
        lsr
        lsr
        sta outtab,x
        jmp orb_n
orb_pwm
        tya
        sta outtab,x
        jmp orb_n
orb_418
        tya
        lsr
        lsr
        lsr
        lsr
        ora tmp
        sta outtab,x
orb_n
        inx
        bne orb_l
        rts

set_tempo                       ; zatrzask = 2463120 / bpm - 1  (PAL, 24 PPQN)
        lda #$90
        sta dv0
        lda #$95
        sta dv1
        lda #$25
        sta dv2
        lda #0
        ldx #24
stp_l
        asl dv0
        rol dv1
        rol dv2
        rol
        bcs stp_s
        cmp bpm
        bcc stp_n
stp_s
        sbc bpm
        inc dv0
stp_n
        dex
        bne stp_l
        lda dv0
        sec
        sbc #1
        sta $dc04
        lda dv1
        sbc #0
        sta $dc05
        rts

set_rate
        ldx rate
        lda nmi_lat_lo,x
        sta $dd04
        lda nmi_lat_hi,x
        sta $dd05
        lda smode               ; PWM: czestotliwosc glosu 3 = 2^20 / okres
        cmp #1
        bne sr_out
        lda pwm_f_lo,x
        sta SID+$0e
        lda pwm_f_hi,x
        sta SID+$0f
sr_out
        rts

; ===========================================================================
;  Ekran
; ===========================================================================
set_row                         ; X = wiersz -> m_ptr / m_col
        lda row_lo,x
        sta m_ptr
        sta m_col
        lda row_hi,x
        sta m_ptr+1
        clc
        adc #>(COLRAM-SCREEN)
        sta m_col+1
        rts

draw_static
        ldx #0
dst_c
        lda #$20
        sta SCREEN,x
        sta SCREEN+$100,x
        sta SCREEN+$200,x
        sta SCREEN+$2e8,x
        lda #$0c
        sta COLRAM,x
        sta COLRAM+$100,x
        sta COLRAM+$200,x
        sta COLRAM+$2e8,x
        inx
        bne dst_c
        lda #<static_txt
        sta m_str
        lda #>static_txt
        sta m_str+1
dst_l                           ; wpisy: wiersz, kolumna, kolor, tekst..., $ff
        ldy #0
        lda (m_str),y
        cmp #$ff
        beq dst_out
        tax
        jsr set_row
        ldy #1
        lda (m_str),y
        clc
        adc m_ptr
        sta m_ptr
        sta m_col
        bcc dst_nc
        inc m_ptr+1
        inc m_col+1
dst_nc
        ldy #2
        lda (m_str),y
        sta tmpcol
        lda m_str
        clc
        adc #3
        sta m_str
        bcc dst_nc2
        inc m_str+1
dst_nc2
        ldy #0
dst_ch
        lda (m_str),y
        cmp #$ff
        beq dst_end
        sta (m_ptr),y
        lda tmpcol
        sta (m_col),y
        iny
        bne dst_ch
dst_end
        iny
        tya
        clc
        adc m_str
        sta m_str
        bcc dst_l
        inc m_str+1
        jmp dst_l
dst_out
        rts

; --- siatka -------------------------------------------------------------------
draw_grid
        jsr calc_tail
        lda #0
        sta dg_t
dg_trk
        lda dg_t                ; etykieta: nazwa + /dzielnik
        clc
        adc #GRID_ROW
        tax
        jsr set_row
        lda dg_t
        asl
        asl
        clc
        adc dg_t                ; *5
        tax
        ldy #0
dg_nm
        lda trk_names,x
        sta (m_ptr),y
        stx tmp
        ldx dg_t
        lda trk_color,x
        sta (m_col),y
        ldx tmp
        inx
        iny
        cpy #5
        bne dg_nm
        lda #$2f                ; '/'
        sta (m_ptr),y
        lda #$0b
        sta (m_col),y
        iny
        ldx dg_t
        lda div,x
        ora #$30
        sta (m_ptr),y
        lda #$0f
        sta (m_col),y
        lda #0
        sta dg_s
dg_cell
        lda dg_t
        ldx dg_s
        jsr draw_cell
        inc dg_s
        lda dg_s
        cmp #16
        bne dg_cell
        inc dg_t
        lda dg_t
        cmp #4
        bne dg_trk
        rts

calc_tail                       ; ogony dlugich nut basu
        ldx #15
        lda #0
ct_c
        sta bs_tail,x
        dex
        bpl ct_c
        ldx #0
ct_l
        lda bs_note,x
        beq ct_n
        lda bs_len,x
        sta tmp
        stx tmpx
ct_k
        dec tmp
        beq ct_d
        inx
        txa
        and #15
        tax
        lda bs_note,x
        bne ct_d
        lda #1
        sta bs_tail,x
        jmp ct_k
ct_d
        ldx tmpx
ct_n
        inx
        cpx #16
        bne ct_l
        rts

; A = sciezka, X = krok: rysuje komorke (2 znaki)
draw_cell
        sta dc_t
        stx dc_s
        clc
        adc #GRID_ROW
        tax
        jsr set_row
        lda dc_s
        asl
        clc
        adc #GRID_COL
        sta dc_y
        lda #0
        sta dc_rev
        ldx dc_s
        lda dc_t
        bne dc_1
        lda am_on,x             ; AMEN
        bne lb_fix1
        jmp dc_empty
lb_fix1
        lda am_slice,x
        asl
        tay
        lda slice_names,y
        sta dc_c1
        lda slice_names+1,y
        sta dc_c2
        lda am_ghost,x
        beq dc_a1
        lda #$0b
        bne dc_a2
dc_a1
        txa
        and #1
        tay
        lda amen_cols,y
dc_a2
        sta dc_col
        jmp dc_fill
dc_1
        cmp #1
        bne dc_2
        lda pd_type,x           ; PAD
        beq dc_empty
        cmp #$ff
        bne dc_p1
        lda #$2d
        sta dc_c1
        sta dc_c2
        lda #$0f
        sta dc_col
        jmp dc_fill
dc_p1
        tay
        lda pad_cols-1,y
        sta dc_col
        lda pd_pitch,x
        clc
        adc #24                 ; C3 (36) - 12
        jsr note_chars
        jmp dc_fill
dc_2
        cmp #2
        bne dc_3
        lda bs_note,x           ; BASS
        bne dc_b1
        lda bs_tail,x
        beq dc_empty
        lda #$3d                ; '=='
        sta dc_c1
        sta dc_c2
        lda #$06
        sta dc_col
        jmp dc_put
dc_b1
        jsr note_chars
        txa
        and #1
        tay
        lda bass_cols,y
        sta dc_col
        jmp dc_fill
dc_3
        lda sy_note,x           ; SYNTH
        beq dc_empty
        jsr note_chars
        txa
        and #1
        tay
        lda syn_cols,y
        sta dc_col
        jmp dc_fill
dc_empty
        lda #$2e
        sta dc_c1
        lda #$20
        sta dc_c2
        txa
        and #3
        beq dc_e1
        lda #$0b
        bne dc_e2
dc_e1
        lda #$0c
dc_e2
        sta dc_col
        jmp dc_put
dc_fill
        lda #$80
        sta dc_rev
dc_put
        lda playing             ; glowica
        beq dc_cur
        ldx dc_t
        lda ts,x
        cmp dc_s
        bne dc_cur
        lda #$07
        sta dc_col
        lda dc_c1
        cmp #$2e
        bne dc_cur
        lda #$2a                ; '*'
        sta dc_c1
dc_cur
        lda dc_t                ; kursor = odwrocenie
        cmp cur_t
        bne dc_w
        lda dc_s
        cmp cur_s
        bne dc_w
        lda dc_rev
        eor #$80
        sta dc_rev
        lda #$01
        sta dc_col
dc_w
        ldy dc_y
        lda dc_c1
        ora dc_rev
        sta (m_ptr),y
        lda dc_col
        sta (m_col),y
        iny
        lda dc_c2
        ora dc_rev
        sta (m_ptr),y
        lda dc_col
        sta (m_col),y
        ldx dc_s
        rts

note_chars                      ; A = nuta -> dc_c1/dc_c2 (nazwa), note_oct
        ldy #0
nc_l
        cmp #12
        bcc nc_d
        sbc #12
        iny
        jmp nc_l
nc_d
        sty note_oct
        asl
        tay
        lda note_names,y
        sta dc_c1
        lda note_names+1,y
        sta dc_c2
        rts

update_playheads
        ldx #0
uph_l
        stx uph_t
        lda #$ff
        ldy playing
        beq uph_1
        lda ts,x
uph_1
        cmp drawn_ts,x
        beq uph_n
        pha
        lda drawn_ts,x
        bmi uph_2
        tax
        lda uph_t
        jsr draw_cell
uph_2
        ldx uph_t
        pla
        sta drawn_ts,x
        bmi uph_n
        tax
        lda uph_t
        jsr draw_cell
uph_n
        ldx uph_t
        inx
        cpx #4
        bne uph_l
        rts

; --- linia inspektora ------------------------------------------------------------
draw_insp
        ldx #INSP_ROW
        jsr set_row
        ldy #39
        lda #$20
di_c
        sta (m_ptr),y
        lda #$0f
        sta (m_col),y
        lda #$20
        dey
        bpl di_c
        lda cur_t
        asl
        asl
        clc
        adc cur_t
        tax
        ldy #0
di_n
        lda trk_names,x
        sta (m_ptr),y
        inx
        iny
        cpy #5
        bne di_n
        iny
        lda cur_s
        clc
        adc #1
        jsr put_dec2
        lda #$3a                ; ':'
        sta (m_ptr),y
        iny
        iny
        sty di_y
        ldx cur_s
        lda cur_t
        bne di_1
        lda am_on,x
        bne di_a
        jmp di_none
di_a
        lda am_slice,x
        asl
        tax
        ldy di_y
        lda slice_names,x
        sta (m_ptr),y
        iny
        lda slice_names+1,x
        sta (m_ptr),y
        iny
        iny
        ldx cur_s
        lda am_pitch,x
        jsr put_pitch
        ldx cur_s
        lda am_ghost,x
        beq di_out
        iny
        ldx #0
        jsr put_word
di_out
        rts
di_1
        cmp #1
        bne di_2
        lda pd_type,x
        bne di_p
        jmp di_none
di_p
        cmp #$ff
        bne di_p1
        ldy di_y
        ldx #4                  ; "stop"
        jmp put_word
di_p1
        sec
        sbc #1
        sta tmp
        asl
        clc
        adc tmp
        tax
        ldy di_y
        lda pad_names,x
        sta (m_ptr),y
        iny
        lda pad_names+1,x
        sta (m_ptr),y
        iny
        lda pad_names+2,x
        sta (m_ptr),y
        iny
        iny
        ldx cur_s
        lda pd_pitch,x
        jsr put_pitch
        iny
        ldx cur_s
        lda pd_pitch,x
        clc
        adc #24
        jsr note_chars
        lda dc_c1
        sta (m_ptr),y
        iny
        lda dc_c2
        sta (m_ptr),y
        rts
di_2
        cmp #2
        bne di_3
        lda bs_note,x
        bne di_b
        jmp di_none
di_b
        ldy di_y
        jsr put_note
        iny
        ldx #8                  ; "dl "
        jsr put_word
        ldx cur_s
        lda bs_len,x
        jsr put_dec2
        ldx cur_s
        lda bs_flags,x
        and #1
        beq di_b2
        iny
        ldx #12                 ; "akc"
        jsr put_word
di_b2
        ldx cur_s
        lda bs_flags,x
        and #2
        beq di_b3
        iny
        ldx #16                 ; "sld"
        jsr put_word
di_b3
        rts
di_3
        lda sy_note,x
        beq di_none
        ldy di_y
        jmp put_note
di_none
        ldy di_y
        lda #$2d
        sta (m_ptr),y
        iny
        sta (m_ptr),y
        iny
        sta (m_ptr),y
        rts

put_note                        ; A = nuta, Y = kolumna: "c#3"
        jsr note_chars
        lda dc_c1
        sta (m_ptr),y
        iny
        lda dc_c2
        sta (m_ptr),y
        iny
        lda note_oct
        ora #$30
        sta (m_ptr),y
        iny
        rts

put_word                        ; X = indeks w words (4 znaki, spacje pomijane na koncu)
        lda #4
        sta tmp
pw_l
        lda words,x
        cmp #$20
        beq pw_n
        sta (m_ptr),y
        iny
pw_n
        inx
        dec tmp
        bne pw_l
        rts

put_pitch                       ; A = 0..24 -> "pt +05"
        pha
        lda #$10                ; 'p'
        sta (m_ptr),y
        iny
        lda #$14                ; 't'
        sta (m_ptr),y
        iny
        iny
        pla
        sec
        sbc #12
        bcs pp_pos
        eor #$ff
        adc #1
        pha
        lda #$2d
        bne pp_s
pp_pos
        pha
        lda #$2b
pp_s
        sta (m_ptr),y
        iny
        pla
        jmp put_dec2

put_dec2                        ; A = 0..99 -> 2 cyfry
        ldx #$30
pd2_l
        cmp #10
        bcc pd2_o
        sbc #10
        inx
        bne pd2_l
pd2_o
        pha
        txa
        sta (m_ptr),y
        iny
        pla
        ora #$30
        sta (m_ptr),y
        iny
        rts

put_dec3                        ; A = 0..255 -> 3 znaki (bez zer wiodacych)
        sta tmp
        ldx #$30
        lda tmp
pd3_h
        cmp #100
        bcc pd3_t
        sbc #100
        inx
        bne pd3_h
pd3_t
        sta tmp
        txa
        cmp #$30
        bne pd3_h1
        lda #$20
pd3_h1
        sta (m_ptr),y
        sta tmp_hd
        iny
        ldx #$30
        lda tmp
pd3_tl
        cmp #10
        bcc pd3_o
        sbc #10
        inx
        bne pd3_tl
pd3_o
        sta tmp
        txa
        cmp #$30
        bne pd3_t1
        lda tmp_hd
        cmp #$20
        bne pd3_t0
        lda #$20
        bne pd3_t1
pd3_t0
        lda #$30
pd3_t1
        sta (m_ptr),y
        iny
        lda tmp
        ora #$30
        sta (m_ptr),y
        iny
        rts

; --- parametry ------------------------------------------------------------------
draw_params
        lda #0
        sta dp_i
dp_l
        lda dp_i                ; wiersz = PAR_ROW + i mod 7, kolumna = (i div 7) * 10
        ldx #0
dp_div
        cmp #7
        bcc dp_dv
        sbc #7
        inx
        bne dp_div
dp_dv
        clc
        adc #PAR_ROW
        stx tmp
        tax
        jsr set_row
        lda tmp
        asl
        asl
        clc
        adc tmp
        asl                     ; *10
        sta dp_col
        lda #$0f
        sta tmpcol
        lda #0
        sta dc_rev
        lda dp_i
        cmp par_sel
        bne dp_ns
        lda #$80
        sta dc_rev
        lda #$01
        sta tmpcol
dp_ns
        lda dp_i                ; nazwa (5 znakow)
        asl
        asl
        clc
        adc dp_i
        tax
        ldy dp_col
dp_nm
        lda par_names,x
        ora dc_rev
        sta (m_ptr),y
        lda tmpcol
        sta (m_col),y
        inx
        iny
        tya
        sec
        sbc dp_col
        cmp #5
        bne dp_nm
        lda #$20
        ora dc_rev
        sta (m_ptr),y
        lda tmpcol
        sta (m_col),y
        iny
        sty dp_vy
        ldx dp_i                ; wartosc (4 znaki)
        lda par_var_lo,x
        sta m_str
        lda par_var_hi,x
        sta m_str+1
        ldy #0
        lda (m_str),y
        sta dp_val
        ldy dp_vy
        lda par_fmt,x
        beq dp_num
        cmp #2
        beq dp_rate
        lda par_lbl,x           ; etykieta: (baza + wartosc) * 3
        clc
        adc dp_val
        sta tmp
        asl
        clc
        adc tmp
        tax
        lda #3
        sta tmp
dp_lb
        lda labels,x
        sta (m_ptr),y
        inx
        iny
        dec tmp
        bne dp_lb
        jmp dp_col_v
dp_rate
        lda dp_val
        asl
        clc
        adc dp_val
        tax
        lda rate_txt,x
        sta (m_ptr),y
        iny
        lda rate_txt+1,x
        sta (m_ptr),y
        iny
        lda rate_txt+2,x
        sta (m_ptr),y
        jmp dp_col_v
dp_num
        lda dp_val
        jsr put_dec3
dp_col_v
        ldy dp_vy               ; kolor wartosci
        ldx #3
dp_cv
        lda tmpcol
        cmp #$01
        beq dp_cv1
        lda #$0d
dp_cv1
        sta (m_col),y
        iny
        dex
        bne dp_cv
        inc dp_i
        lda dp_i
        cmp #NUMPAR
        beq dp_out
        jmp dp_l
dp_out
        rts

draw_status
        ldx #0
        jsr set_row
        ldy #27
        ldx #20                 ; "stop"/"play"
        lda playing
        beq ds_s
        ldx #24
ds_s
        lda #4
        sta tmp
ds_w
        lda words,x
        sta (m_ptr),y
        lda #$07
        sta (m_col),y
        inx
        iny
        dec tmp
        bne ds_w
        iny
        lda bpm
        jsr put_dec3
        iny
        lda #$02                ; "bpm"
        sta (m_ptr),y
        iny
        lda #$10
        sta (m_ptr),y
        iny
        lda #$0d
        sta (m_ptr),y
        rts

; ===========================================================================
;  Dane
; ===========================================================================
outv_lo         !byte <out_v_d418, <out_v_pwm, <out_v_pwdc
outv_hi         !byte >out_v_d418, >out_v_pwm, >out_v_pwdc
fmode_bits      !byte $10, $20, $40
bits_mask       !byte $00, $80, $c0, $e0, $f0, $f8, $fc, $fe, $ff
ghost_lvl       !byte 0, 0, 1, 1, 2, 2, 2, 3, 3
bwave_ctrl      !byte $20, $40
swave_ctrl      !byte $40, $20, $10
lfo_inc_lo      !byte <64, <128, <256, <384, <512, <768, <1024, <1536
                !byte <2048, <2560, <3072, <4096, <5120, <6144, <8192, <10240
lfo_inc_hi      !byte >64, >128, >256, >384, >512, >768, >1024, >1536
                !byte >2048, >2560, >3072, >4096, >5120, >6144, >8192, >10240
bitmask         !byte 1, 2, 4, 8, 16, 32, 64, 128
div_keys        !byte 56, 59, 8, 11     ; klawisze 1 2 3 4
amen_cols       !byte $0a, $02
pad_cols        !byte $0d, $07, $03     ; min maj drn
bass_cols       !byte $0e, $04
syn_cols        !byte $03, $05
trk_color       !byte $0a, $0d, $0e, $03
trk_names       !scr "amen pad  bass synth"
note_names      !scr "c-c#d-d#e-f-f#g-g#a-a#b-"
words           !scr "ghststop dl akc sld stopplay"

; akcje klawiszy: kod matrycy -> numer akcji
key_act
        ;     del ret  crR  f7   f1   f3   f5   crD
        !byte 0,  0,   1,   0,   20,  21,  22,  2
        ;     3   w    a    4    z    s    e    lsh
        !byte 18, 9,   11,  19,  0,   0,   0,   0
        ;     5   r    d    6    c    f    t    x
        !byte 0,  0,   12,  0,   0,   0,   0,   15
        ;     7   y    g    8    b    h    u    v
        !byte 0,  0,   10,  0,   0,   0,   6,   0
        ;     9   i    j    0    m    k    o    n
        !byte 0,  0,   7,   0,   0,   13,  0,   0
        ;     +   p    l    -    .    :    @    ,
        !byte 4,  20,  14,  5,   24,  0,   0,   23
        ;     £   *    ;    hom  rsh  =    ^    /
        !byte 0,  0,   0,   0,   0,   0,   0,   0
        ;     1   <-   ctl  2    spc  c=   q    stop
        !byte 16, 0,   0,   17,  3,   0,   8,   0
key_rep                         ; ktore klawisze sie powtarzaja
        !byte 0,0,1,0,0,1,1,1
        !byte 0,0,0,0,0,0,0,0
        !byte 0,0,0,0,0,0,0,0
        !byte 0,0,0,0,0,0,1,0
        !byte 0,0,1,0,0,1,0,0
        !byte 1,0,1,1,1,0,0,1
        !byte 0,0,0,0,0,0,0,0
        !byte 0,0,0,0,0,0,0,0
act_lo
        !byte 0, <(act_right-1), <(act_down-1), <(act_toggle-1), <(act_plus-1), <(act_minus-1)
        !byte <(act_octup-1), <(act_octdn-1), <(act_kprev-1), <(act_knext-1), <(act_ghost-1)
        !byte <(act_accent-1), <(act_slide-1), <(act_lenm-1), <(act_lenp-1), <(act_padstop-1)
        !byte <(act_div-1), <(act_div-1), <(act_div-1), <(act_div-1), <(act_play-1)
        !byte <(act_pprev-1), <(act_pnext-1), <(act_vdec-1), <(act_vinc-1)
act_hi
        !byte 0, >(act_right-1), >(act_down-1), >(act_toggle-1), >(act_plus-1), >(act_minus-1)
        !byte >(act_octup-1), >(act_octdn-1), >(act_kprev-1), >(act_knext-1), >(act_ghost-1)
        !byte >(act_accent-1), >(act_slide-1), >(act_lenm-1), >(act_lenp-1), >(act_padstop-1)
        !byte >(act_div-1), >(act_div-1), >(act_div-1), >(act_div-1), >(act_play-1)
        !byte >(act_pprev-1), >(act_pnext-1), >(act_vdec-1), >(act_vinc-1)

; parametry: kolejnosc w kolumnach po 7
par_names
        !scr "tempo","swing","avol ","pvol ","rate ","bits ","smode"
        !scr "afilt","bwave","bdec ","bsus ","brel ","bgate","benv "
        !scr "bfilt","swave","sdec ","ssus ","srel ","lfosp","lfodp"
        !scr "echon","echot","echof","sfilt","fmode","cut  ","res  "
par_var_lo
        !byte <bpm, <swing, <avol, <pvol, <rate, <bits, <smode
        !byte <afilt, <bwave, <bdec, <bsus, <brel, <bgate, <benv
        !byte <bfilt, <swave, <sdec, <ssus, <srel, <lfosp, <lfodp
        !byte <echon, <echot, <echof, <sfilt, <fmode, <cutoff, <res
par_var_hi
        !byte >bpm, >swing, >avol, >pvol, >rate, >bits, >smode
        !byte >afilt, >bwave, >bdec, >bsus, >brel, >bgate, >benv
        !byte >bfilt, >swave, >sdec, >ssus, >srel, >lfosp, >lfodp
        !byte >echon, >echot, >echof, >sfilt, >fmode, >cutoff, >res
par_min
        !byte 60, 0, 0, 0, 0, 1, 0
        !byte 0, 0, 0, 0, 0, 1, 0
        !byte 0, 0, 0, 0, 0, 0, 0
        !byte 0, 1, 0, 0, 0, 0, 0
par_max
        !byte 200, 3, 8, 8, NUM_RATES-1, 8, 2
        !byte 1, 1, 15, 15, 15, 6, 255
        !byte 1, 2, 15, 15, 15, 15, 15
        !byte 4, 6, 15, 1, 2, 255, 15
par_step
        !byte 1, 1, 1, 1, 1, 1, 1
        !byte 1, 1, 1, 1, 1, 1, 8
        !byte 1, 1, 1, 1, 1, 1, 1
        !byte 1, 1, 1, 1, 1, 2, 1
par_fmt                         ; 0 liczba, 1 etykieta, 2 czestotliwosc
        !byte 0, 0, 0, 0, 2, 0, 1
        !byte 1, 1, 0, 0, 0, 0, 0
        !byte 1, 1, 0, 0, 0, 0, 0
        !byte 0, 0, 0, 1, 1, 0, 0
par_lbl                         ; pierwsza etykieta (w labels, po 4 znaki)
        !byte 0, 0, 0, 0, 0, 0, 0
        !byte 3, 5, 0, 0, 0, 0, 0
        !byte 3, 7, 0, 0, 0, 0, 0
        !byte 0, 0, 0, 3, 10, 0, 0
par_apply                       ; 1 tempo, 2 czestotl., 3 tablice wyjscia, 4 tryb, 5 pad
        !byte 1, 0, 0, 5, 2, 3, 4
        !byte 0, 0, 0, 0, 0, 0, 0
        !byte 0, 0, 0, 0, 0, 0, 0
        !byte 0, 0, 0, 0, 3, 0, 0
labels
        !scr "418pwmpdcoffon sawpulpulsawtrilp bp hp "

static_txt
        !byte 0, 0, $0d
        !scr "sidgroove amen v0.2"
        !byte $ff
        !byte 2, GRID_COL, $0b
        !scr "1       2       3       4"
        !byte $ff
        !byte 10, 0, $0c
        !scr "parametry: f3 f5 wybor  , . zmiana"
        !byte $ff
        !byte 19, 0, $0c
        !scr "crsr ruch  spacja wstaw/usun  + - pt"
        !byte $ff
        !byte 20, 0, $0c
        !scr "u j oktawa  q w plaster/pad  g ghost"
        !byte $ff
        !byte 21, 0, $0c
        !scr "k l dlugosc  a akcent  d slide (bas)"
        !byte $ff
        !byte 22, 0, $0c
        !scr "x stop padu  1-4 dzielnik  f1/p play"
        !byte $ff
        !byte 23, 0, $0b
        !scr "smode: 418 / pwm (bez padu) / pdc"
        !byte $ff
        !byte $ff

row_lo
        !byte <(SCREEN+0*40), <(SCREEN+1*40), <(SCREEN+2*40), <(SCREEN+3*40), <(SCREEN+4*40)
        !byte <(SCREEN+5*40), <(SCREEN+6*40), <(SCREEN+7*40), <(SCREEN+8*40), <(SCREEN+9*40)
        !byte <(SCREEN+10*40), <(SCREEN+11*40), <(SCREEN+12*40), <(SCREEN+13*40), <(SCREEN+14*40)
        !byte <(SCREEN+15*40), <(SCREEN+16*40), <(SCREEN+17*40), <(SCREEN+18*40), <(SCREEN+19*40)
        !byte <(SCREEN+20*40), <(SCREEN+21*40), <(SCREEN+22*40), <(SCREEN+23*40), <(SCREEN+24*40)
row_hi
        !byte >(SCREEN+0*40), >(SCREEN+1*40), >(SCREEN+2*40), >(SCREEN+3*40), >(SCREEN+4*40)
        !byte >(SCREEN+5*40), >(SCREEN+6*40), >(SCREEN+7*40), >(SCREEN+8*40), >(SCREEN+9*40)
        !byte >(SCREEN+10*40), >(SCREEN+11*40), >(SCREEN+12*40), >(SCREEN+13*40), >(SCREEN+14*40)
        !byte >(SCREEN+15*40), >(SCREEN+16*40), >(SCREEN+17*40), >(SCREEN+18*40), >(SCREEN+19*40)
        !byte >(SCREEN+20*40), >(SCREEN+21*40), >(SCREEN+22*40), >(SCREEN+23*40), >(SCREEN+24*40)

; czestotliwosci SID (PAL), C-0 .. B-7
freq_lo
        !byte $16, $27, $39, $4b, $5f, $74, $8a, $a1, $ba, $d4, $f0, $0e
        !byte $2d, $4e, $71, $96, $be, $e7, $14, $42, $74, $a9, $e0, $1b
        !byte $5a, $9c, $e2, $2d, $7b, $cf, $27, $85, $e8, $51, $c1, $37
        !byte $b4, $38, $c4, $59, $f7, $9d, $4e, $0a, $d0, $a2, $81, $6d
        !byte $67, $70, $89, $b2, $ed, $3b, $9c, $13, $a0, $45, $02, $da
        !byte $ce, $e0, $11, $64, $da, $76, $39, $26, $40, $89, $04, $b4
        !byte $9c, $c0, $23, $c8, $b4, $eb, $72, $4c, $80, $12, $08, $68
        !byte $39, $80, $45, $90, $68, $d6, $e3, $99, $00, $24, $10, $ff
freq_hi
        !byte $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $01, $02
        !byte $02, $02, $02, $02, $02, $02, $03, $03, $03, $03, $03, $04
        !byte $04, $04, $04, $05, $05, $05, $06, $06, $06, $07, $07, $08
        !byte $08, $09, $09, $0a, $0a, $0b, $0c, $0d, $0d, $0e, $0f, $10
        !byte $11, $12, $13, $14, $15, $17, $18, $1a, $1b, $1d, $1f, $20
        !byte $22, $24, $27, $29, $2b, $2e, $31, $34, $37, $3a, $3e, $41
        !byte $45, $49, $4e, $52, $57, $5c, $62, $68, $6e, $75, $7c, $83
        !byte $8b, $93, $9c, $a5, $af, $b9, $c4, $d0, $dd, $ea, $f8, $ff

; ===========================================================================
;  Zmienne i pattern (domyslny motyw)
; ===========================================================================
playing     !byte 0
tick        !byte 11
abs         !byte $ff
ts          !byte $ff, $ff, $ff, $ff
go          !byte 0, 0, 0, 0
drawn_ts    !byte $ff, $ff, $ff, $ff
div         !byte 1, 8, 4, 1

; parametry
bpm         !byte 170
swing       !byte 0
avol        !byte 8
pvol        !byte 6
rate        !byte 0
bits        !byte 8
smode       !byte 0
afilt       !byte 0
bwave       !byte 0
bdec        !byte 9
bsus        !byte 6
brel        !byte 11
bgate       !byte 5
benv        !byte 32
bfilt       !byte 1
swave       !byte 0
sdec        !byte 4
ssus        !byte 4
srel        !byte 8
lfosp       !byte 8
lfodp       !byte 13
echon       !byte 2
echot       !byte 3
echof       !byte 8
sfilt       !byte 0
fmode       !byte 0
cutoff      !byte 50
res         !byte 10

; stan silnika
pad_on      !byte 0
cur_pad_k   !byte 0
cur_pad_p   !byte 12
b_tgt       !word 0
b_frq       !word 0
b_gcnt      !word 0
b_gate_on   !byte 0
b_slide     !byte 0
b_gliding   !byte 0
fenv        !byte 0
s_note      !byte 0
s_ad        !byte 0
s_sr        !byte 0
s_gcnt      !byte 0
e_cur       !byte 0
e_at        !byte 0
echo_at     !byte 0, 0, 0, 0
echo_lvl    !byte 0, 0, 0, 0
echo_act    !byte 0, 0, 0, 0
lfo_ph      !word 0
acc_lo      !byte 0
acc_hi      !byte 0

; klawiatura
kb_now      !byte $ff, $ff, $ff, $ff, $ff, $ff, $ff, $ff
kb_prev     !byte $ff, $ff, $ff, $ff, $ff, $ff, $ff, $ff
kb_shift    !byte 0
kb_any      !byte 0
rowmask     !byte 0
held_key    !byte $ff
held_cnt    !byte 0
kq_buf      !byte 0, 0, 0, 0, 0, 0, 0, 0
kq_r        !byte 0
kq_w        !byte 0
key         !byte 0

; UI
cur_t       !byte 0
cur_s       !byte 0
par_sel     !byte 0
grid_dirty  !byte 0
par_dirty   !byte 0
need_out    !byte 0

; robocze
tmp         !byte 0
tmpx        !byte 0
itmp        !byte 0             ; tylko w przerwaniu
itmpx       !byte 0
tmpv        !byte 0
tmpk        !byte 0
tmpc        !byte 0
tmpm        !byte 0
tmp_m       !byte 0
tmp_lo      !byte 0
tmp_hi      !byte 0
tmp_hd      !byte 0
tmpcol      !byte 0
delta       !byte 0
lo_lim      !byte 0
hi_lim      !byte 0
dv0         !byte 0
dv1         !byte 0
dv2         !byte 0
dg_t        !byte 0
dg_s        !byte 0
dc_t        !byte 0
dc_s        !byte 0
dc_y        !byte 0
dc_c1       !byte 0
dc_c2       !byte 0
dc_col      !byte 0
dc_rev      !byte 0
note_oct    !byte 0
uph_t       !byte 0
di_y        !byte 0
dp_i        !byte 0
dp_col      !byte 0
dp_vy       !byte 0
dp_val      !byte 0
bs_tail     !fill 16, 0

; zapamietane wartosci do wstawiania
mm_slice    !byte 0
mm_apitch   !byte 12
mm_ghost    !byte 0
mm_ptype    !byte 1
mm_ppitch   !byte 12
mm_bnote    !byte 24
mm_blen     !byte 1
mm_bflags   !byte 0
mm_snote    !byte 55

; pattern: AMEN (plastry: 0 bd 1 sd 2 s2 3 so 4 h1 5 h2 6 h3 7 hs)
am_on       !byte 1,0,1,0, 1,0,1,1, 1,1,1,0, 1,0,1,0
am_slice    !byte 0,0,5,0, 1,0,5,7, 5,7,0,0, 2,0,5,0
am_pitch    !byte 12,12,12,12, 12,12,12,12, 12,12,12,12, 12,12,12,12
am_ghost    !byte 0,0,1,0, 0,0,1,0, 1,0,0,0, 0,0,1,0
; PAD: 0 pusty, 1 min, 2 maj, 3 drn, $ff stop; wysokosc 0..24 (12 = C)
pd_type     !byte 1,0,0,0, 0,0,0,0, 1,0,0,0, 0,0,0,0
pd_pitch    !byte 12,12,12,12, 12,12,12,12, 7,12,12,12, 12,12,12,12
; BASS: nuta (0 = pusto), dlugosc, flagi (1 akcent, 2 slide)
bs_note     !byte 12,0,0,0, 0,15,0,0, 20,0,0,0, 0,0,22,0
bs_len      !byte 1,1,1,1, 1,1,1,1, 1,1,1,1, 1,1,1,1
bs_flags    !byte 0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0
; SYNTH
sy_note     !byte 0,0,60,0, 0,63,0,0, 62,0,0,0, 0,0,55,0

; ===========================================================================
;  Tablice generowane i bufory (wyrownane do stron)
; ===========================================================================
        !source "gen/tables.asm"
        !align 255, 0
outtab      !fill 256, 0
code_end

        !source "gen/samples.asm"
