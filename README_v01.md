# SIDGROOVE v0.1: groovebox na Commodore 64

To nie jest tracker. Program działa jak sekwencer krokowy w stylu automatów perkusyjnych:
siatka 16 kroków × 5 ścieżek, edycja w czasie grania, filtr kręcony na żywo, swing i wyciszanie ścieżek.

```
  SIDGROOVE      * C64 GROOVEBOX *  V0.1

 BPM 124   SWING 001   CUT 040   RES 010
 ENV 096   CHORD MIN   NOTE ---   PLAY

       1       2       3       4
 KICK  O . . . o . . O O . O . o . . .
 SNARE o . . . O . . . o . . . O . . .
 HAT   o . O . o . O . o . . . o . O O
 BASS  O . O O o O . O O . O . O . O O
 CHORD o . O . o . . O o . O . o . O .
       ^
```

## Uruchomienie
- Gotowy plik to `sidgroove.prg`. W VICE: `x64sc sidgroove.prg` (albo przeciągnij plik do okna emulatora).
- Na prawdziwym C64: przez SD2IEC, Ultimate albo Kung Fu Flash, potem `LOAD"SIDGROOVE",8` i `RUN`.
- Program jest napisany pod PAL (50 Hz). Na NTSC zagra około 20% szybciej.

## Sterowanie
| Klawisz | Działanie |
|---|---|
| kursory | ruch po siatce |
| SPACJA | włącza/wyłącza krok (na basie i akordzie wstawia ostatnią nutę) |
| `+` / `-` | nuta o pół tonu w górę/dół |
| `U` / `J` | nuta o oktawę w górę/dół |
| `F1` lub `P` | play/stop |
| `Z` / `X` | tempo −/+ (60–200 BPM) |
| `S` | swing 0–3 (ramki opóźnienia nieparzystych kroków) |
| `C` / `V` | cutoff filtra −/+ |
| `B` / `N` | rezonans −/+ |
| `E` | ilość obwiedni filtra (0/32/64/96/128), czyli „acid” na basie |
| `M` | akord dur/moll |
| `1`–`5` | wyciszenie ścieżki |
| `K` | czyszczenie ścieżki pod kursorem |

Wszystkie klawisze mają autorepeat, więc przytrzymanie `V` płynnie otwiera filtr.

## Silnik
- **Głos 1 to perkusja.** Kick, snare i hat są robione programowo z tabel (fala i częstotliwość na każdą ramkę) i dzielą jeden głos z priorytetem kick > snare > hat.
- **Głos 2 to bas.** Piła przechodzi przez filtr dolnoprzepustowy, a każda nuta otwiera obwiednię filtra.
- **Głos 3 to akord.** Arpeggio (pryma, tercja, kwinta) zmienia się co ramkę, a szerokość impulsu jest modulowana (PWM).
- Każdy dźwięk zaczyna się od „hard restartu” (1 ramka), żeby ADSR startował czysto.
- Tempo liczy 16-bitowy akumulator co ramkę (`przyrost = BPM × 87`), więc BPM jest dokładne, a nie tylko „ramki na krok”.
- Silnik działa w przerwaniu rastrowym. Obsługa KERNAL (`$EA31`) dalej skanuje klawiaturę.

## Budowanie
- ACME: `acme sidgroove.asm` (dyrektywa `!to` daje `sidgroove.prg`).
- Bez ACME: `python3 tools/asm6502.py sidgroove.asm sidgroove.prg sidgroove.sym`. To mały asembler dla podzbioru składni ACME użytego w tym projekcie.

## Testy i podgląd dźwięku
- `python3 tools/test_sidgroove.py` uruchamia `.prg` na emulatorze 6502 w Pythonie. Sprawdza timing kroków, długość taktu, zapisy do SID, edycję z klawiatury, mute i tempo, a w konsoli rysuje ekran.
- `python3 tools/render_wav.py` tworzy `preview.wav`: 8 taktów z ruchami filtra i zmianą akordu. Użyty model SID jest tylko przybliżony; prawdziwe brzmienie daje VICE albo C64.

## Pomysły na dalsze wersje
- Parameter locks: cutoff i decay ustawiane osobno na każdym kroku.
- Akcent i slide na basie (jak w 303).
- Kilka patternów (A/B/C/D) i ich łańcuchowanie, fill.
- Różne długości ścieżek (polimetria).
- Zapis i odczyt na dyskietce.
- Sterowanie paddlem lub myszą 1351, sample `$D418`, sync MIDI.
