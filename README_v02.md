# SIDGROOVE AMEN v0.2: groovebox z samplami na C64

Plik: **`sidgroove2.prg`** (42 KB, PAL). Na TeensyROM wybierz plik z listy i uruchom.
Jeśli BASIC zgłosi `?OUT OF MEMORY` po `RUN`, wpisz `SYS 2061`.
Stara wersja bez sampli: `sidgroove.prg` (opis w `README_v01.md`).

```
sidgroove amen v0.2        play 170 bpm
        1       2       3       4
amen /1 bd. h2. sd. h2hsh2hsbd. s2. h2.
pad  /8 c-. . . . . . . g-. . . . . . .
bass /4 c-. . . . d#. . g#. . . . . a#.
synth/1 . . c-. . d#. . d-. . . . . g-.

amen  01: bd pt +00
```

## Ścieżki
| ścieżka | co gra | na kroku |
|---|---|---|
| AMEN | 8 plastrów breaka, 8 kHz / 8 bit | plaster, pitch ±12, ghost (ciszej) |
| PAD | pętle min / maj / drn, 4 kHz | pad + transpozycja albo STOP |
| BASS | głos 1 SID | nuta, długość 1–16, akcent, slide |
| SYNTH | głos 2 SID, PWM z LFO | nuta, echo (powtórzenia na tym samym głosie) |

Amen i pad są zmiksowane w jeden strumień na głosie 3. Każda ścieżka ma dzielnik zegara /1 /2 /4 /8.
Domyślny pattern to Twój motyw z prototypu.

## Klawisze
| klawisz | działanie |
|---|---|
| kursory (SHIFT = w lewo / w górę) | ruch po siatce |
| SPACJA | wstaw / usuń krok (wstawia ostatnio użyte ustawienia) |
| `+` `-` | pitch o pół tonu (amen, pad, bas, synth) |
| `U` `J` | oktawa w górę / w dół |
| `Q` `W` | poprzedni / następny plaster amena albo pad |
| `G` | ghost na amenie |
| `K` `L` | długość nuty basu (ogon `==` na siatce) |
| `A` / `D` | akcent / slide basu |
| `X` | STOP padu na kroku |
| `1`–`4` | dzielnik ścieżki amen / pad / bass / synth: 1→2→4→8→1 |
| F1 albo `P` | play / stop |
| F3 / F5 | poprzedni / następny parametr |
| `,` `.` | zmniejsz / zwiększ parametr |

## Parametry
| | |
|---|---|
| TEMPO, SWING | 60–200 BPM, swing 0–3 tyknięć (z 6) na co drugiej 16-tce |
| AVOL, PVOL | głośność amena i padu (0–8) |
| RATE | crush: 8.0 / 6.0 / 5.0 / 4.0 / 3.0 / 2.0 / 1.5 / 1.0 kHz (pitch zostaje, spada tylko częstotliwość) |
| BITS | redukcja bitów 8…1 |
| SMODE | sposób grania sampli: `418`, `pwm`, `pdc` (patrz niżej) |
| AFILT | sample przez filtr (tylko pwm/pdc) |
| BWAVE BDEC BSUS BREL BGATE BENV BFILT | bas: piła/puls, ADSR, długość bramki, obwiednia filtra, filtr on/off |
| SWAVE SDEC SSUS SREL LFOSP LFODP | synth: puls/piła/trójkąt, ADSR, szybkość i głębokość LFO na PWM |
| ECHON ECHOT ECHOF | echo: liczba powtórzeń, odstęp w krokach, wygaszanie (x/16) |
| SFILT FMODE CUT RES | synth przez filtr, tryb filtra lp/bp/hp, cutoff, rezonans |

## Tryby sampli (SMODE): do sprawdzenia na Twoim 8580
- **418** (domyślny): 4 bity przez rejestr głośności, a głos 3 jest zamrożony jako stałe napięcie. To znana technika na 8580.
  Ma jednak jedną wadę: głośność mnoży całe wyjście SID-a, więc **bas i synth są modulowane amplitudą przez sample**.
  Słychać to jako brud lub „pompowanie”, zwłaszcza przy padzie grającym bez przerwy.
- **pwm**: 8 bitów przez szerokość impulsu na głosie 3, z oscylatorem restartowanym co próbkę.
  Nie rusza głośności, więc syntezatory są czyste, a sample mogą iść przez filtr (AFILT).
  Wymaga więcej czasu procesora, więc **pad w tym trybie jest wyłączony**. Może być słychać nośną 8 kHz.
- **pdc**: eksperyment. Szerokość impulsu na zamrożonym oscylatorze; na części układów 8580 daje poziom DC.
  Jeśli jest cisza, ten tryb na Twoim SID-zie nie działa.

## Budżet procesora (zmierzony w emulatorze: CPU + CIA + bad line VIC-a)
| tryb | NMI (sample) | wolne dla ekranu | uwagi |
|---|---|---|---|
| 418, motyw | 80% | 11% | bez zgubionych próbek, tempo równe |
| 418, wszystkie kroki z pitchem | 88% | 2% | ekran wolniej reaguje, dźwięk OK |
| pwm (bez padu) | 72–81% | 10–18% | |
| po STOP | 0% | ~95% | NMI wyłączone |

Wyjście amena zgadza się z danymi próbka w próbkę, a kroki trafiają w czas z dokładnością ok. 2 ms.
Edycja pojawia się na ekranie po 40–140 ms. Niższe RATE zwalnia procesor.

## Budowanie
```
python3 tools/gen_data.py                          # sample + tablice -> gen/
python3 tools/asm6502.py sidgroove2.asm sidgroove2.prg
python3 tools/test_sidgroove2.py                   # testy w emulatorze
python3 tools/render2.py 11.3 0 podglad.wav        # przybliżony podgląd audio (smode 0/1/2)
```
Źródło jest w składni ACME (`acme sidgroove2.asm` też powinien zadziałać).
Sample leżą w `samples/`, konwersja jest w `tools/gen_data.py`.
