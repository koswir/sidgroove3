# SIDGROOVE amen v0.3.3: sample groovebox for the C64

File: **`sidgroove3.prg`** (49 KB, PAL, SID 8580). On the TeensyROM, pick the file and run it.
If BASIC says `?OUT OF MEMORY` after `RUN`, type `SYS 2061`.
Older versions: `sidgroove2.prg` (`README_v02.md`, Polish), `sidgroove.prg` (`README_v01.md`).

Four tracks of 16 steps:

| track | what it plays |
|---|---|
| AMEN | sliced amen break (8 slices), 4-bit samples through `$D418` or PWM on voice 3 |
| PAD  | looped chords (min / maj / drone), sample at half rate |
| BASS | SID voice 1 |
| SYNT | SID voice 2, with echo |

Version 0.3 adds 16 patterns, 8 scenes (chains of patterns), a sound snapshot per pattern, a PERFORM page with a joystick and momentary effects, per-step probability and ratchets, 4 tempo-synced LFOs, a filter envelope, disk save/load and MIDI clock out.

## Screen

The top row is on every page:

```
sidgroove3 seq ed01 pl01 1>2 170 apbs > *
           |   |    |    |   |   |    | |
           |   |    |    |   |   |    | +-- * = sound changed but not saved in the pattern (C= S)
           |   |    |    |   |   |    +---- > = playing, . = stopped
           |   |    |    |   |   +--------- track letters, "-" = muted
           |   |    |    |   +------------- tempo
           |   |    |    +----------------- scene playing (1-8 = A-H, "-" = none) > scene queued for the next bar
           |   |    +---------------------- pattern playing
           |   +--------------------------- pattern being edited
           +------------------------------- page: seq / par / prf (the VIS page has no text)
```

## Keys on every page

| key | action |
|---|---|
| F1 | play / stop. Plays the edited pattern in a loop and does NOT load its sound |
| F3 / F5 / F7 / F8 | pages SEQ / PARAMS / PERFORM / VIS (F8 = SHIFT + F7) |
| Z X C V | mute AMEN / PAD / BASS / SYNT |
| C= + S | save the current sound and mutes into the edited pattern |
| SHIFT + S / SHIFT + L | save / load the project to disk. Only works when stopped. Confirm with RETURN |

"CRSR ⇔" means the left/right cursor key without SHIFT, "CRSR ⇕" the up/down key without SHIFT.

## SEQ page (F3)

```
        1 . . . 2 . . . 3 . . . 4 . . .
am/1 16 bd. h2. sd. h2hsh2hsbd. s2. h2.
pd/8 16 mi. . . . . . . mi. . . . . . .
bs/4 16 c-. . . . d#. . g#. . . . . a#.
sy/1 12 . . c-. . d#. . d-. . .

amen 01: slbd  pt+00 pr100 rt  -
```

`/1 /2 /4 /8` is the track's divider in this pattern: how many 16ths one step lasts.
The number after it is the track's length in this pattern (1–16 steps). A shorter track loops on its own (polymeter); steps past the length are dimmed and not played.
The bottom line is the inspector: the fields of the step under the cursor, the active field in yellow.

| key | action |
|---|---|
| W / S | track up / down |
| A / D | step left / right (repeats when held) |
| SPACE | step on / off (a new step gets the last value you used on that track) |
| DEL | clear the step and its flags |
| R / F | previous / next field (RETURN = next field too) |
| CRSR ⇔ / CRSR ⇕ | field + 1 / − 1 |
| SHIFT + CRSR | big step: octave for notes and pitch, 2 slices, 4 for length |
| . | ghost (amen, quieter) / accent (bass, synth: level + 2, bass filter envelope × 1.5) |
| / | slide (bass) / STOP (pad: stops the chord) |
| : / ; / = | hi-hat on the bass or synth track: short / mid / long (the three keys left of RETURN) |
| C= + 1 2 3 4 | divider /1 /2 /4 /8 for this track in this pattern, takes effect at the next bar |
| C= + 5 / C= + 6 | track length − 1 / + 1 (1–16), at once |
| Q / E | previous / next pattern (stops at 1 and 16, no wrap-around) |
| C= + C / C= + V | copy / paste the track with its divider and length. Paste into the same track, or bass ↔ synth (synth → bass: note lengths 1) |

Fields per track:

| track | fields |
|---|---|
| AMEN | slice (bd sd s2 so h1 h2 h3 hs), pitch −12..+12, probability, ratchet |
| PAD  | chord (min maj drn), pitch −12..+12, probability |
| BASS | note (C0..B7) or hat (h1 h2 h3), length 1..16 steps, probability, ratchet |
| SYNT | note (C0..B7) or hat (h1 h2 h3), probability, ratchet |

**Hats.** The SID has three voices and all are busy (voice 3 makes the samples), so hi-hats are a kind of step on the bass and synth tracks: on that step the voice plays white noise instead of a note, gate 1 tick, release short / mid / long (`h1` `h2` `h3` in the grid, in white). The level is the track's level (accent `.` = +2), the hat skips the filter, and probability and ratchet work as for notes (ratchet x3 = hat roll). On the synth track the echo repeats hats too. On a hat step CRSR + / − in the note field changes the hat length.

Probability: 100 / 75 / 50 / 25 %. Ratchet: x2 or x3 hits inside the step.
Colours in the grid: orange = ghost/accent, white = ratchet, purple = probability below 100 %, yellow = cursor; the playing step is shown in reverse.
On the bass row `====` is the tail of a long note and `>` after the note name marks a slide.

## PARAMS page (F5)

Blue parameters belong to the sound and are stored per pattern (C= + S). Green ones are global.
WSAD selects, CRSR ⇔ / ⇕ change the value (+ SHIFT = bigger step), Q / E change the edited pattern.
**J** puts the selected parameter on the joystick up/down, **SHIFT + J** on left/right (sound parameters only).

| parameter | range | meaning |
|---|---|---|
| ALVL | 0–8 | amen level |
| BOOST | 0–4 | amen overdrive: each step adds gain, with soft clipping above |
| PLVL | 0–8 | pad level (0 = pad off) |
| RATE | 8.0–1.0 | sample rate in kHz (lower = grittier and lower pitch) |
| BITS | 1–8 | bit depth of the samples |
| AFILT | off/on | amen through the SID filter. PWM mode only: in 418 mode it shows `--`, because the 418 sample is the volume register itself, which comes after the filter |
| BSAW BPUL BTRI | off/on | bass waveforms, any combination |
| BLVL | 0–8 | bass level (SID sustain) |
| BDEC | 0–15 | bass release |
| BGATE | 1–12 | bass gate length in ticks (6 = one 16th) for length 1 |
| BFILT | off/on | bass through the filter |
| BPWR / BPWD | rate / 0–15 | bass pulse width LFO |
| SSAW SPUL STRI | off/on | synth waveforms |
| SLVL SDEC SGATE SFILT | | the same for the synth |
| SPWR / SPWD | rate / 0–15 | synth pulse width LFO |
| VIBR / VIBD | rate / 0–15 | synth vibrato LFO (15 = about ±1 semitone) |
| ECHON | 0–4 | number of synth echoes |
| ECHOT | 1–8 | echo spacing in 16ths |
| ECHOF | 0–15 | echo feedback: each echo is level × ECHOF/16 |
| FMODE | lp/bp/hp | filter mode |
| CUT / RES | 0–255 / 0–15 | cutoff (exponential: one step = 1/40 octave, see below) / resonance |
| ESRC | off/bas/syn/amn | what triggers the filter envelope |
| EDEP / EDEC | 0–15 | filter envelope depth / decay |
| FLFOR / FLFOD | rate / 0–15 | filter LFO |
| TEMPO | 60–200 | BPM (global) |
| SWING | 0–3 | delays every second 16th by 0–3 ticks of 24 PPQN (global) |
| SMODE | 418/pwm | sample output (global, see below) |
| MIDI | off/seq/pas/dat/nam | MIDI clock out, interface type (global) |
| DRIVE | 8–11 | disk drive number (global) |
| PROJ | 1–16 | project number = file name `SG3-PROJ-nn` (global) |
| JOYV / JOYH | parameter | what the joystick moves up/down and left/right (global) |
| FIRE | off/rol/crs/flt/drm | the effect on the fire button (global) |

**CUT** goes through an exponential curve to the SID's full 11-bit cutoff, so every step is the same musical distance: about 73 = the old 8, 116 = the old 20, 164 = the old 50, 255 = fully open. The filter envelope and filter LFO add to CUT before the curve, so they sweep in the same musical steps. Projects saved with the first v0.3 are converted when loaded.

LFO rates: `/16 /8 /4 /2` = a sixteenth, eighth, quarter, half note; `1br 2br 4br 8br` = 1 to 8 bars. All LFOs are triangles synced to the tempo and restart with play.

**SMODE**
- `418`: samples through the volume register. Clean, but quieter, and the volume register also scales the SID voices.
- `pwm`: samples as pulse width on voice 3. Louder, but you hear a whine at the sample rate. There is not enough CPU time for the pad in this mode, so the pad is off.

## PERFORM page (F7)

The page shows, from the top: the 8 scene chains A–H (the playing scene, the queued scene and the playing slot are marked, the chain cursor in yellow), then for each track an activity bar, a mini grid of the playing pattern and its playhead, then what the joystick and FIRE control, and which momentary effects are active.

| key | action |
|---|---|
| 1 – 8 | start scene A–H at the next bar (starts playback when stopped) |
| Z X C V | mutes |
| hold Q | roll: repeats the last amen hit every 1/32 |
| hold E | crush: sample rate drops to 2 kHz |
| hold R | filter wide open |
| hold F | drums only (the other tracks are muted while held) |
| joystick (port 2) | up/down and left/right move JOYV / JOYH, fire = the FIRE effect. CUT moves 1 step per tick (24 per beat), small-range parameters 1 step every 4 ticks |
| WSAD | cursor in the chains |
| CRSR ⇔ / ⇕ | pattern in the slot + 1 / − 1. On an empty slot either key copies the slot before it (the first slot gets the edited pattern) |
| SHIFT + CRSR | ± 4 |
| SPACE | end of the chain here |
| RETURN | start the scene under the cursor |
| C= + C / C= + V | copy / paste the whole edited pattern (steps, sound, dividers, lengths) |

## VIS page (F8)

No text, only four outlines in the middle of the screen, one on top of the other, made as a picture source for video glitchers:

| outline | track | colour | lit |
|---|---|---|---|
| square (top layer) | AMEN | blue, kick (bd) light blue, crush cyan | 4 ticks on every hit |
| triangle | PAD | purple | one step on a new chord |
| diamond | BASS | red, accent light red, hat yellow | while the bass gate is on |
| 16-gon (bottom layer) | SYNTH | green, echo light green, hat yellow | while the synth gate is on |

A muted track stays dark; everything is dark when stopped. The outlines are switched by the interrupt in the same tick as the sound, so they stay in time even with the heaviest patterns. Where two outlines cross, the cell belongs to the upper one (a C64 cell can have one colour), so the lower outline has a small gap there.
Keys on the VIS page: F1, Z X C V mutes, 1–8 scenes, hold Q E R F effects, joystick, F3 / F5 / F7 back to the other pages. No disk access from here (no room for the questions).

## How patterns, scenes and sounds work

- A **scene** is a chain of up to 16 patterns, one bar each (for example `1 1 1 2`). It loops.
- Scene changes are quantized to the next bar, and all playheads restart from step 1.
- When the chain moves to **another** pattern (1 → 2), every track starts again from step 1. When the same pattern repeats (1 → 1), slow tracks (/2 /4 /8) and shortened tracks keep running, so a 2-bar /2 track or a 6-step polymeter goes on across the bars.
- A pattern's **sound** (the blue parameters and the mutes) is loaded only when the pattern actually changes: in `1 1 1 2` the sound is loaded when the chain gets to 2 and back to 1, not on the repeats. Your knob turns (and joystick moves) stay until then.
- Pressing the scene key again (even of the scene that is playing) loads its sound again: an easy way back after a tweak.
- F1 plays only the edited pattern and never changes the sound, so you can compose and tweak freely. C= + S stores the result in the pattern.
- A new divider takes effect at the next bar, and the track starts again from step 1.

## Disk

SHIFT + S saves the whole project (16 patterns with their sounds, dividers and track lengths, 8 scenes, global settings) as `SG3-PROJ-nn` on drive DRIVE, replacing an older file of the same name. SHIFT + L loads it. Only when stopped; confirm with RETURN, any other key cancels.
Projects saved by earlier v0.3 versions load fine: their cutoff values are converted and every track gets length 16.
The program switches the KERNAL on for this, so it works with any drive the KERNAL can talk to (1541, SD2IEC, TeensyROM's drive emulation...).

## MIDI clock

Set MIDI to the type of MIDI interface the TeensyROM emulates (`seq` Sequential, `pas` Passport/Sentech, `dat` Datel/Siel, `nam` Namesoft). The C64 then sends Start, 24 clocks per quarter note and Stop. Nothing is received.

## Limits and honest notes

- **Not tried on real hardware yet:** disk save/load (tested only against an emulated KERNAL) and MIDI out (tested against an emulated 6850). Please try saving to a test project number first.
- **Joystick and keyboard share wires.** While the stick is pushed or fire is held, keys in keyboard rows 0–4 cannot be read (most letters, digits 3–8, F keys, cursor keys, RETURN, DEL). Q (roll), 1, 2, SPACE and the C= / SHIFT keys still work.
- The sample player takes 72–90 % of the CPU. With heavy patterns (pitched amen on every step, ratchets, the pad, all LFOs on) the screen updates and key handling can get very slow, but the sound keeps its timing, and F1 (stop) is handled directly by the interrupt so it always works.
- Amen hit timing: within about 3.5 ms (measured in the emulator).
- PAL only (tempo and sample rates are computed for the PAL clock).

## Building

```
python3 tools/gen_data3.py
python3 tools/asm6502.py sidgroove3.asm sidgroove3.prg sidgroove3.sym
python3 tools/test_sidgroove3.py        # 146 checks in the C64 model
python3 tools/render3.py 6 0            # approximate audio preview -> preview3_418.wav
```
Sources: `sidgroove3.asm` (header), `sg3/core.asm` (start, sample player, disk, MIDI), `sg3/seq.asm` (sequencer, sound engine, keyboard), `sg3/ui.asm` (pages), `sg3/data.asm` (tables, variables).
