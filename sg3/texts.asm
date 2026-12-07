; ===========================================================================
;  Texts (help pages, messages) - placed after the tables, $cxxx
; ===========================================================================
; --- texts ---------------------------------------------------------------------------
txt_seq
            !byte 10, 0, 15
            !scr "wsad move    crsr lr +1   crsr ud -1", 0
            !byte 11, 0, 15
            !scr "shift+crsr: big step / octave", 0
            !byte 12, 0, 15
            !scr "space on/off  del clear  r / f field", 0
            !byte 13, 0, 15
            !scr ".  ghost/accent    /  slide, pad stop", 0
            !byte 14, 0, 15
            !scr "q e  pattern -/+   c= 1-4  div 1/2/4/8", 0
            !byte 15, 0, 15
            !scr "c= c / c= v  copy / paste track", 0
            !byte 16, 0, 15
            !scr "c= 5 / c= 6  track length -/+", 0
            !byte 17, 0, 12
            !scr "f1 play  f3 seq  f5 params  f7 perform", 0
            !byte 18, 0, 12
            !scr "z x c v mute   c= s save sound to pat", 0
            !byte 19, 0, 12
            !scr "shift s/l  save/load disk   f8 visual", 0
            !byte 20, 0, 15
            !scr ": ; =  hat short/mid/long (bass, synth)", 0
            !byte 21, 0, 11
            !scr "colours: ", 0
            !byte 21, 9, 8
            !scr "ghost/acc ", 0
            !byte 21, 19, 1
            !scr "ratchet ", 0
            !byte 21, 27, 4
            !scr "prob<100", 0
            !byte $ff
txt_par
            !byte 18, 0, 15
            !scr "wsad select  crsr lr +  crsr ud -", 0
            !byte 19, 0, 15
            !scr "shift+crsr big step   q e  pattern", 0
            !byte 20, 0, 15
            !scr "j / shift j  parameter to joystick", 0
            !byte 21, 0, 15
            !scr "c= s  save sound + mutes to pattern", 0
            !byte 23, 0, 14
            !scr "sound (per pattern)", 0
            !byte 23, 21, 13
            !scr "global", 0
            !byte $ff
txt_perf
            !byte 11, 0, 10
            !scr "amen", 0
            !byte 12, 0, 3
            !scr "pad", 0
            !byte 13, 0, 5
            !scr "bass", 0
            !byte 14, 0, 14
            !scr "synt", 0
            !byte 16, 0, 12
            !scr "joy u/d", 0
            !byte 17, 0, 12
            !scr "joy l/r", 0
            !byte 18, 0, 12
            !scr "fire", 0
            !byte 19, 0, 12
            !scr "fx", 0
            !byte 21, 0, 15
            !scr "1-8 scene  zxcv mute  hold q e r f fx", 0
            !byte 22, 0, 15
            !scr "wsad chain  crsr +/- pattern  spc end", 0
            !byte 23, 0, 15
            !scr "return play scene  c= c/v copy pattern", 0
            !byte $ff

