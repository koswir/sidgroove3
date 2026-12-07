; ===========================================================================
;  SIDGROOVE v0.1 - groovebox (step sequencer) dla Commodore 64
;  To NIE jest tracker: siatka 16 krokow x 5 sciezek, edycja na zywo,
;  filtr krecony w trakcie grania, swing, mute.
;
;  Glosy SID:
;    glos 1 - perkusja (kick > snare > hat, programowe "drumy" z tabel)
;    glos 2 - bas (pila, przez filtr dolnoprzepustowy + obwiednia filtra)
;    glos 3 - akord (arpeggio moll/dur w kazdej ramce, PWM)
;
;  Asembler: ACME  ->  acme sidgroove.asm   (powstaje sidgroove.prg)
;  Uruchomienie: x64sc sidgroove.prg   (VICE, PAL)
; ===========================================================================

        !cpu 6502
        !to "sidgroove.prg", cbm

; --- sprzet / KERNAL --------------------------------------------------------
SID     = $d400
SCREEN  = $0400
COLRAM  = $d800
GETIN   = $ffe4
IRQ_END = $ea31         ; standardowa obsluga IRQ KERNAL (skanowanie klawiatury)

; --- zero page --------------------------------------------------------------
ZP0     = $fb           ; wskaznik do ekranu
ZP1     = $fd           ; wskaznik do pamieci kolorow

; --- uklad ekranu -----------------------------------------------------------
NUMTRK   = 5
GRID_ROW = 6            ; pierwsza sciezka
GRID_COL = 7            ; kolumna kroku 0 (kroki co 2 kolumny)
PH_ROW   = GRID_ROW + NUMTRK ; wiersz "glowicy" odtwarzania

F_BPM    = 2*40 + 5     ; pozycje pol statusu (wiersze 2 i 3, offset < 256)
F_SWING  = 2*40 + 17
F_CUT    = 2*40 + 27
F_RES    = 2*40 + 37
F_ENV    = 3*40 + 5
F_CHORD  = 3*40 + 17
F_NOTE   = 3*40 + 28
F_PLAY   = 3*40 + 34

CH_ON    = $51          ; pelne kolko
CH_OFF   = $2e          ; kropka
CH_BEAT  = $57          ; puste kolko (co 4 kroki)
CH_HEAD  = $1e          ; strzalka w gore

BASS_GATE = 4           ; dlugosc bramki basu w ramkach
CH_GATE   = 6           ; dlugosc bramki akordu w ramkach
MAX_NOTE  = 87          ; +7 (kwinta akordu) musi zmiescic sie w tabeli

; --- klawisze (PETSCII z GETIN) ---------------------------------------------
K_UP    = $91
K_DOWN  = $11
K_LEFT  = $9d
K_RIGHT = $1d
K_F1    = $85

; ===========================================================================
;  BASIC: 2026 SYS2061
; ===========================================================================
        * = $0801
        !word basic_next
        !word 2026
        !byte $9e, $32, $30, $36, $31, 0
basic_next
        !word 0

; ===========================================================================
;  Start ($080d)
; ===========================================================================
start
        sei
        cld
        lda #0
        sta $d020
        sta $d021
        lda #$80
        sta $028a               ; autorepeat wszystkich klawiszy
        jsr sid_init
        jsr calc_tempo
        jsr draw_static

        lda #$7f                ; wylacz przerwania CIA
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #<irq
        sta $0314
        lda #>irq
        sta $0315
        lda #$1b
        sta $d011
        lda #$80
        sta $d012               ; przerwanie rastrowe, 50 Hz (PAL)
        lda #$01
        sta $d01a
        lda #$ff
        sta $d019
        cli

; --- petla glowna: klawiatura + rysowanie -----------------------------------
main
        jsr GETIN
        cmp #0
        beq main_draw
        sta last_key
        jsr handle_key
main_draw
        jsr draw_grid
        jsr draw_names
        jsr draw_status
        jsr draw_playhead
        jmp main

; ===========================================================================
;  Przerwanie: silnik dzwieku, raz na ramke
; ===========================================================================
irq
        lda #$ff
        sta $d019
        jsr engine_frame
        jmp IRQ_END

engine_frame
        lda playing
        beq ef_voices
        lda swing_wait          ; opozniony (swingowany) krok?
        beq ef_acc
        dec swing_wait
        bne ef_acc
        ldx cur_step
        jsr trigger_step
ef_acc
        clc                     ; akumulator tempa: przepelnienie = nowy krok
        lda acc_lo
        adc inc_lo
        sta acc_lo
        lda acc_hi
        adc inc_hi
        sta acc_hi
        bcc ef_voices
        lda cur_step
        clc
        adc #1
        and #$0f
        sta cur_step
        tax
        and #1
        beq ef_now              ; kroki parzyste zawsze od razu
        lda swing
        beq ef_now
        sta swing_wait          ; nieparzyste spoznione o 'swing' ramek
        jmp ef_voices
ef_now
        jsr trigger_step
ef_voices
        jsr drum_frame
        jsr bass_frame
        jsr chord_frame
        jsr filter_frame
        rts

; --- uruchomienie dzwiekow kroku X ------------------------------------------
trigger_step
        lda mute+0
        bne ts_snare
        lda pat+0,x
        beq ts_snare
        ldy #0
        jmp ts_drum
ts_snare
        lda mute+1
        bne ts_hat
        lda pat+16,x
        beq ts_hat
        ldy #1
        jmp ts_drum
ts_hat
        lda mute+2
        bne ts_bass
        lda pat+32,x
        beq ts_bass
        ldy #2
ts_drum
        lda drum_start,y
        sta drum_idx
        lda drum_ad,y
        sta drum_adv
        lda drum_sr,y
        sta drum_srv
        lda #1
        sta drum_hr
ts_bass
        lda mute+3
        bne ts_chord
        lda pat+48,x
        beq ts_chord
        sta bass_note
        lda #1
        sta bass_hr
ts_chord
        lda mute+4
        bne ts_done
        lda pat+64,x
        beq ts_done
        sta ch_note
        lda #1
        sta ch_hr
ts_done
        rts

; --- glos 1: perkusja --------------------------------------------------------
;  Kazdy dzwiek zaczyna sie od "hard restartu" (1 ramka bramki off + ADSR 0),
;  potem tabela: fala / starszy bajt czestotliwosci na kazda ramke.
drum_frame
        lda drum_hr
        beq df_run
        lda #0
        sta drum_hr
        sta SID+5
        sta SID+6
        lda #$08
        sta SID+4
        rts
df_run
        ldx drum_idx
        cpx #$ff
        beq df_done
        lda dwave,x
        beq df_end
        sta tmp
        lda drum_adv
        sta SID+5
        lda drum_srv
        sta SID+6
        lda #0
        sta SID+0
        lda dfreq,x
        sta SID+1
        lda tmp
        sta SID+4
        inx
        stx drum_idx
df_done
        rts
df_end
        lda #$ff
        sta drum_idx
        rts

; --- glos 2: bas -------------------------------------------------------------
bass_frame
        lda bass_hr
        beq bf_run
        lda #0
        sta bass_hr
        sta SID+12
        sta SID+13
        lda #$08
        sta SID+11
        lda #1
        sta bass_start
        rts
bf_run
        lda bass_start
        beq bf_gate
        lda #0
        sta bass_start
        ldx bass_note
        lda freq_lo,x
        sta SID+7
        lda freq_hi,x
        sta SID+8
        lda #$09                ; A=0 D=9
        sta SID+12
        lda #$04                ; S=0 R=4
        sta SID+13
        lda #$21                ; pila + bramka
        sta SID+11
        lda #BASS_GATE
        sta bass_gate
        lda env_amt             ; obwiednia filtra startuje od nowa
        sta fenv
        rts
bf_gate
        lda bass_gate
        beq bf_done
        dec bass_gate
        bne bf_done
        lda #$20
        sta SID+11
bf_done
        rts

; --- glos 3: akord (arpeggio) -----------------------------------------------
chord_frame
        lda ch_hr
        beq cf_run
        lda #0
        sta ch_hr
        sta SID+19
        sta SID+20
        lda #$08
        sta SID+18
        lda #1
        sta ch_start
        rts
cf_run
        lda ch_start
        beq cf_arp
        lda #0
        sta ch_start
        sta arp_i
        lda #$05                ; A=0 D=5
        sta SID+19
        lda #$58                ; S=5 R=8
        sta SID+20
        lda #CH_GATE
        sta ch_gate
        lda #$41                ; puls + bramka
        sta ch_ctrl
        lda #1
        sta ch_active
cf_arp
        lda ch_active
        beq cf_done
        lda ch_gate
        beq cf_note
        dec ch_gate
        bne cf_note
        lda #$40                ; puszczamy bramke, arpeggio gra w release
        sta ch_ctrl
cf_note
        lda chord_type          ; 0 = moll, 3 = dur
        clc
        adc arp_i
        tax
        lda arp_ofs,x
        clc
        adc ch_note
        tax
        lda freq_lo,x
        sta SID+14
        lda freq_hi,x
        sta SID+15
        lda pwc_lo              ; PWM: szerokosc $400..$bff
        clc
        adc #$28
        sta pwc_lo
        sta SID+16
        lda pwc_hi
        adc #0
        sta pwc_hi
        and #$07
        clc
        adc #$04
        sta SID+17
        lda ch_ctrl
        sta SID+18
        inc arp_i
        lda arp_i
        cmp #3
        bne cf_done
        lda #0
        sta arp_i
cf_done
        rts

; --- filtr: cutoff + obwiednia (tylko bas) -----------------------------------
filter_frame
        lda cutoff
        clc
        adc fenv
        bcc ff_ok
        lda #$ff
ff_ok
        sta SID+$16
        lda #0
        sta SID+$15
        lda fenv                ; fenv -= fenv/4
        lsr
        lsr
        sta tmp
        lda fenv
        sec
        sbc tmp
        cmp #4
        bcs ff_env
        lda #0
ff_env
        sta fenv
        lda res
        asl
        asl
        asl
        asl
        ora #$02                ; filtr tylko na glosie 2
        sta SID+$17
        lda #$1f                ; low-pass, glosnosc 15
        sta SID+$18
        rts

; ===========================================================================
;  Inicjalizacja / tempo
; ===========================================================================
sid_init
        ldx #$18
        lda #0
si_l
        sta SID,x
        dex
        bpl si_l
        lda #$08                ; szerokosc impulsu glosu 1 = 50%
        sta SID+3
        lda #$1f
        sta SID+$18
        lda #$ff
        sta drum_idx
        rts

; inc = bpm * 87   (65536 / (50 ramek * 60 s / 4 kroki na cwiercnute) ~ 87.4)
calc_tempo
        lda #0
        sta mul_t
        sta mul_hi
        sta tmp_lo
        sta tmp_hi
        lda bpm
        sta mul_lo
        lda #87
        sta mul_t
        ldx #8
ct_l
        lsr mul_t
        bcc ct_s
        clc
        lda tmp_lo
        adc mul_lo
        sta tmp_lo
        lda tmp_hi
        adc mul_hi
        sta tmp_hi
ct_s
        asl mul_lo
        rol mul_hi
        dex
        bne ct_l
        sei
        lda tmp_lo
        sta inc_lo
        lda tmp_hi
        sta inc_hi
        cli
        rts

; ===========================================================================
;  Klawiatura
; ===========================================================================
handle_key
        ldx #0
hk_l
        cmp key_tab,x
        beq hk_go
        inx
        cpx #NUMKEYS
        bne hk_l
        rts
hk_go
        lda key_hi,x            ; skok przez RTS
        pha
        lda key_lo,x
        pha
        rts

; X = indeks komorki pod kursorem
cell_idx
        lda cur_t
        asl
        asl
        asl
        asl
        ora cur_s
        tax
        rts

k_up
        lda cur_t
        beq k_rts
        dec cur_t
k_rts
        rts
k_down
        lda cur_t
        cmp #NUMTRK-1
        beq k_rts
        inc cur_t
        rts
k_left
        lda cur_s
        sec
        sbc #1
        and #$0f
        sta cur_s
        rts
k_right
        lda cur_s
        clc
        adc #1
        and #$0f
        sta cur_s
        rts

k_space
        jsr cell_idx
        lda cur_t
        cmp #3
        bcs ks_mel
        lda pat,x               ; perkusja: wl/wyl
        eor #1
        sta pat,x
        rts
ks_mel
        ldy cur_t
        lda pat,x
        beq ks_set
        sta last_note-3,y       ; zapamietaj nute i wyczysc
        lda #0
        sta pat,x
        rts
ks_set
        lda last_note-3,y
        sta pat,x
        rts

; zmiana nuty o wartosc w 'delta' (komorka musi byc nutowa i niepusta)
note_add
        lda cur_t
        cmp #3
        bcc na_out
        jsr cell_idx
        lda pat,x
        beq na_out
        clc
        adc delta
        beq na_out              ; < 1
        bmi na_out
        cmp #MAX_NOTE+1
        bcs na_out
        sta pat,x
        ldy cur_t
        sta last_note-3,y
na_out
        rts

k_plus
        lda #1
        sta delta
        jmp note_add
k_minus
        lda #$ff
        sta delta
        jmp note_add
k_octup
        lda #12
        sta delta
        jmp note_add
k_octdn
        lda #$f4                ; -12
        sta delta
        jmp note_add

k_play
        lda playing
        bne kp_stop
        sei
        lda #15
        sta cur_step
        lda #$ff
        sta acc_lo
        sta acc_hi
        lda #0
        sta swing_wait
        lda #1
        sta playing
        cli
        rts
kp_stop
        sei
        lda #0
        sta playing
        sta swing_wait
        sta ch_active
        sta bass_gate
        sta SID+4
        sta SID+11
        sta SID+18
        lda #$ff
        sta drum_idx
        cli
        rts

k_bpm_dn
        lda bpm
        cmp #61
        bcc kb_out
        dec bpm
        jmp calc_tempo
k_bpm_up
        lda bpm
        cmp #200
        bcs kb_out
        inc bpm
        jmp calc_tempo
kb_out
        rts

k_swing
        lda swing
        clc
        adc #1
        and #3
        sta swing
        rts

k_cut_dn
        lda cutoff
        sec
        sbc #2
        bcs kc_s
        lda #0
kc_s
        sta cutoff
        rts
k_cut_up
        lda cutoff
        clc
        adc #2
        bcc kc_s
        lda #$ff
        sta cutoff
        rts

k_res_dn
        lda res
        beq kr_out
        dec res
kr_out
        rts
k_res_up
        lda res
        cmp #15
        beq kr_out
        inc res
        rts

k_env
        lda env_amt
        clc
        adc #32
        cmp #129
        bcc ke_s
        lda #0
ke_s
        sta env_amt
        rts

k_chord
        lda chord_type
        eor #3
        sta chord_type
        rts

k_mute
        lda last_key
        sec
        sbc #$31                ; '1'..'5' -> 0..4
        tax
        lda mute,x
        eor #1
        sta mute,x
        rts

k_clear
        lda cur_t
        asl
        asl
        asl
        asl
        tax
        ldy #16
        lda #0
kcl_l
        sta pat,x
        inx
        dey
        bne kcl_l
        rts

key_tab
        !byte K_UP, K_DOWN, K_LEFT, K_RIGHT, $20, $2b, $2d, $55, $4a
        !byte K_F1, $50, $5a, $58, $53, $43, $56, $42, $4e, $45, $4d
        !byte $31, $32, $33, $34, $35, $4b
key_end
NUMKEYS = key_end - key_tab
key_lo
        !byte <(k_up-1), <(k_down-1), <(k_left-1), <(k_right-1), <(k_space-1)
        !byte <(k_plus-1), <(k_minus-1), <(k_octup-1), <(k_octdn-1)
        !byte <(k_play-1), <(k_play-1), <(k_bpm_dn-1), <(k_bpm_up-1)
        !byte <(k_swing-1), <(k_cut_dn-1), <(k_cut_up-1), <(k_res_dn-1)
        !byte <(k_res_up-1), <(k_env-1), <(k_chord-1)
        !byte <(k_mute-1), <(k_mute-1), <(k_mute-1), <(k_mute-1), <(k_mute-1)
        !byte <(k_clear-1)
key_hi
        !byte >(k_up-1), >(k_down-1), >(k_left-1), >(k_right-1), >(k_space-1)
        !byte >(k_plus-1), >(k_minus-1), >(k_octup-1), >(k_octdn-1)
        !byte >(k_play-1), >(k_play-1), >(k_bpm_dn-1), >(k_bpm_up-1)
        !byte >(k_swing-1), >(k_cut_dn-1), >(k_cut_up-1), >(k_res_dn-1)
        !byte >(k_res_up-1), >(k_env-1), >(k_chord-1)
        !byte >(k_mute-1), >(k_mute-1), >(k_mute-1), >(k_mute-1), >(k_mute-1)
        !byte >(k_clear-1)

; ===========================================================================
;  Ekran
; ===========================================================================
; X = wiersz -> ZP0 = adres ekranu, ZP1 = adres koloru
set_row_ptr
        lda row_lo,x
        sta ZP0
        sta ZP1
        lda row_hi,x
        sta ZP0+1
        clc
        adc #>(COLRAM-SCREEN)
        sta ZP1+1
        rts

; X = wiersz, A = kolor
color_row
        pha
        jsr set_row_ptr
        pla
        ldy #39
cr_l
        sta (ZP1),y
        dey
        bpl cr_l
        rts

draw_static
        ldx #0
ds_l
        lda template,x
        sta SCREEN,x
        lda template+250,x
        sta SCREEN+250,x
        lda template+500,x
        sta SCREEN+500,x
        lda template+750,x
        sta SCREEN+750,x
        lda #$0c
        sta COLRAM,x
        sta COLRAM+250,x
        sta COLRAM+500,x
        sta COLRAM+750,x
        inx
        cpx #250
        bne ds_l
        ldx #0
        lda #$0d
        jsr color_row
        ldx #2
        lda #$0f
        jsr color_row
        ldx #3
        lda #$0f
        jsr color_row
        ldx #5
        lda #$0b
        jsr color_row
        ldx #PH_ROW
        lda #$01
        jsr color_row
        rts

draw_grid
        lda #0
        sta dg_t
        sta dg_p
dg_trk
        ldx dg_t
        txa
        clc
        adc #GRID_ROW
        tax
        jsr set_row_ptr
        lda #0
        sta dg_s
dg_step
        ldx dg_p
        lda pat,x
        beq dg_off
        ldx dg_t
        lda trk_col,x
        sta dg_c
        lda #CH_ON
        jmp dg_cur
dg_off
        lda dg_s
        and #3
        bne dg_off2
        lda #$0c
        sta dg_c
        lda #CH_BEAT
        jmp dg_cur
dg_off2
        lda #$0b
        sta dg_c
        lda #CH_OFF
dg_cur
        sta dg_ch
        lda dg_t
        cmp cur_t
        bne dg_put
        lda dg_s
        cmp cur_s
        bne dg_put
        lda dg_ch               ; kursor = negatyw
        ora #$80
        sta dg_ch
        lda #$01
        sta dg_c
dg_put
        lda dg_s
        asl
        clc
        adc #GRID_COL
        tay
        lda dg_ch
        sta (ZP0),y
        lda dg_c
        sta (ZP1),y
        inc dg_p
        inc dg_s
        lda dg_s
        cmp #16
        bne dg_step
        inc dg_t
        lda dg_t
        cmp #NUMTRK
        beq dg_done
        jmp dg_trk
dg_done
        rts

; nazwy sciezek: kolor sciezki albo ciemnoszary gdy wyciszona
draw_names
        lda #0
        sta dg_t
dn_l
        lda dg_t
        clc
        adc #GRID_ROW
        tax
        jsr set_row_ptr
        ldx dg_t
        lda trk_col,x
        ldy mute,x
        beq dn_c
        lda #$0b
dn_c
        ldy #5
dn_y
        sta (ZP1),y
        dey
        bne dn_y
        inc dg_t
        lda dg_t
        cmp #NUMTRK
        bne dn_l
        rts

draw_playhead
        ldx #PH_ROW
        jsr set_row_ptr
        ldy #GRID_COL
        lda #$20
dp_l
        sta (ZP0),y
        iny
        cpy #GRID_COL+32
        bne dp_l
        lda playing
        beq dp_out
        lda cur_step
        asl
        clc
        adc #GRID_COL
        tay
        lda #CH_HEAD
        sta (ZP0),y
dp_out
        rts

draw_status
        lda bpm
        ldx #F_BPM
        jsr put_dec3
        lda swing
        ldx #F_SWING
        jsr put_dec3
        lda cutoff
        ldx #F_CUT
        jsr put_dec3
        lda res
        ldx #F_RES
        jsr put_dec3
        lda env_amt
        ldx #F_ENV
        jsr put_dec3
        ldy chord_type          ; 0 / 3
        ldx #0
dst_ch
        lda txt_minmaj,y
        sta SCREEN+F_CHORD,x
        iny
        inx
        cpx #3
        bne dst_ch
        lda playing
        asl
        asl
        tay
        ldx #0
dst_pl
        lda txt_stopplay,y
        sta SCREEN+F_PLAY,x
        iny
        inx
        cpx #4
        bne dst_pl
        ; nuta pod kursorem
        lda cur_t
        cmp #3
        bcc dst_nonote
        jsr cell_idx
        lda pat,x
        beq dst_nonote
        ldy #$30                ; cyfra oktawy
dst_oct
        cmp #12
        bcc dst_name
        sbc #12
        iny
        jmp dst_oct
dst_name
        sty SCREEN+F_NOTE+2
        asl
        tax
        lda note_names,x
        sta SCREEN+F_NOTE
        lda note_names+1,x
        sta SCREEN+F_NOTE+1
        rts
dst_nonote
        lda #$2d
        sta SCREEN+F_NOTE
        sta SCREEN+F_NOTE+1
        sta SCREEN+F_NOTE+2
        rts

; A = wartosc 0..255, X = offset na ekranie (< 256) -> 3 cyfry
put_dec3
        ldy #$30
pd_h
        cmp #100
        bcc pd_t0
        sbc #100
        iny
        jmp pd_h
pd_t0
        sty pd_d
        ldy #$30
pd_t
        cmp #10
        bcc pd_o
        sbc #10
        iny
        jmp pd_t
pd_o
        ora #$30
        sta SCREEN+2,x
        tya
        sta SCREEN+1,x
        lda pd_d
        sta SCREEN,x
        rts

; ===========================================================================
;  Dane
; ===========================================================================
; perkusja: start w tabelach, ADSR
drum_start  !byte kick_t-dwave, snare_t-dwave, hat_t-dwave
drum_ad     !byte $08, $08, $02
drum_sr     !byte $06, $05, $00

; fala ($81 szum, $11 trojkat, $41 puls, gate off = parzyste) / freq hi, 0 = koniec
dwave
kick_t  !byte $81, $11, $11, $11, $11, $11, $10, 0
snare_t !byte $81, $41, $81, $81, $81, $81, $80, 0
hat_t   !byte $81, $81, $80, 0
dfreq
        !byte $38, $14, $0e, $0a, $07, $05, $05, 0
        !byte $d0, $1a, $b8, $a8, $98, $88, $80, 0
        !byte $f0, $f0, $f0, 0

arp_ofs     !byte 0, 3, 7,  0, 4, 7
trk_col     !byte $0a, $07, $0d, $0e, $03

txt_minmaj   !scr "minmaj"
txt_stopplay !scr "stopplay"
note_names   !scr "c-c#d-d#e-f-f#g-g#a-a#b-"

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

row_lo
        !byte <(SCREEN+0*40), <(SCREEN+1*40), <(SCREEN+2*40), <(SCREEN+3*40)
        !byte <(SCREEN+4*40), <(SCREEN+5*40), <(SCREEN+6*40), <(SCREEN+7*40)
        !byte <(SCREEN+8*40), <(SCREEN+9*40), <(SCREEN+10*40), <(SCREEN+11*40)
        !byte <(SCREEN+12*40), <(SCREEN+13*40), <(SCREEN+14*40), <(SCREEN+15*40)
        !byte <(SCREEN+16*40), <(SCREEN+17*40), <(SCREEN+18*40), <(SCREEN+19*40)
        !byte <(SCREEN+20*40), <(SCREEN+21*40), <(SCREEN+22*40), <(SCREEN+23*40)
        !byte <(SCREEN+24*40)
row_hi
        !byte >(SCREEN+0*40), >(SCREEN+1*40), >(SCREEN+2*40), >(SCREEN+3*40)
        !byte >(SCREEN+4*40), >(SCREEN+5*40), >(SCREEN+6*40), >(SCREEN+7*40)
        !byte >(SCREEN+8*40), >(SCREEN+9*40), >(SCREEN+10*40), >(SCREEN+11*40)
        !byte >(SCREEN+12*40), >(SCREEN+13*40), >(SCREEN+14*40), >(SCREEN+15*40)
        !byte >(SCREEN+16*40), >(SCREEN+17*40), >(SCREEN+18*40), >(SCREEN+19*40)
        !byte >(SCREEN+20*40), >(SCREEN+21*40), >(SCREEN+22*40), >(SCREEN+23*40)
        !byte >(SCREEN+24*40)

; ekran: 25 wierszy x 40 znakow (male litery w zrodle = duze na C64)
template
        !scr "  sidgroove      * c64 groovebox *  v0.1"
        !scr "                                        "
        !scr " bpm 000   swing 000   cut 000   res 000"
        !scr " env 000   chord min   note ---   stop  "
        !scr "                                        "
        !scr "       1       2       3       4        "
        !scr " kick                                   "
        !scr " snare                                  "
        !scr " hat                                    "
        !scr " bass                                   "
        !scr " chord                                  "
        !scr "                                        "
        !scr "                                        "
        !scr " glos 1 wspolny: kick > snare > hat     "
        !scr "                                        "
        !scr " kursory ruch       spacja wl/wyl       "
        !scr " + -     nuta       u j    oktawa       "
        !scr " f1/p    play/stop  1-5    mute         "
        !scr " z x     tempo      s      swing        "
        !scr " c v     cutoff     b n    rezonans     "
        !scr " e       obw.filtra m      dur/moll     "
        !scr " k       czysc sciezke                  "
        !scr "                                        "
        !scr "                                        "
        !scr "                                        "
template_end

; ===========================================================================
;  Zmienne + domyslny pattern
; ===========================================================================
playing     !byte 0
cur_step    !byte 15
swing_wait  !byte 0
acc_lo      !byte 0
acc_hi      !byte 0
inc_lo      !byte 0
inc_hi      !byte 0
bpm         !byte 124
swing       !byte 1
cutoff      !byte 40
res         !byte 10
env_amt     !byte 96
chord_type  !byte 0
mute        !byte 0, 0, 0, 0, 0

drum_idx    !byte $ff
drum_hr     !byte 0
drum_adv    !byte 0
drum_srv    !byte 0
bass_note   !byte 0
bass_hr     !byte 0
bass_start  !byte 0
bass_gate   !byte 0
fenv        !byte 0
ch_note     !byte 0
ch_hr       !byte 0
ch_start    !byte 0
ch_gate     !byte 0
ch_ctrl     !byte 0
ch_active   !byte 0
arp_i       !byte 0
pwc_lo      !byte 0
pwc_hi      !byte 0

cur_t       !byte 0
cur_s       !byte 0
last_key    !byte 0
last_note   !byte 33, 57
delta       !byte 0
tmp         !byte 0
tmp_lo      !byte 0
tmp_hi      !byte 0
mul_lo      !byte 0
mul_hi      !byte 0
mul_t       !byte 0
pd_d        !byte 0
dg_t        !byte 0
dg_s        !byte 0
dg_p        !byte 0
dg_c        !byte 0
dg_ch       !byte 0

; pattern: 5 sciezek x 16 krokow. Perkusja 0/1, bas/akord: nuta (0 = pauza)
pat
        !byte 1,0,0,0, 0,0,0,1, 1,0,1,0, 0,0,0,0     ; kick
        !byte 0,0,0,0, 1,0,0,0, 0,0,0,0, 1,0,0,0     ; snare
        !byte 0,0,1,0, 0,0,1,0, 0,0,0,0, 0,0,1,1     ; hat
        !byte 33,0,33,45, 0,33,0,43, 33,0,36,0, 31,0,33,40  ; bas (A-moll)
        !byte 0,0,57,0, 0,0,0,57, 0,0,57,0, 0,0,52,0  ; akord
