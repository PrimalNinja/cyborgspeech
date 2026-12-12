# CPC SPEECH v2: formant synthesis (round 2, on the PC so far)

(c) 2026 Cyborg Unicorn Pty Ltd

## 1. What v2 is

- **The aim:** clear, expressive speech made by synthesis, not stored sound. The sounds go in ROM, the dictionary in RAM, and a game can keep only compiled phoneme lists.
- **Where it is:** `tools/synth2.js` makes it on the PC, doing what the CPC will do. The Z80 version is the next step.

**What happens to the text:**

| Step | What it does | Where |
|---|---|---|
| Words to phonemes | CMUdict first, NRL's rules for anything not in it. ARPAbet, with stress | `toPhonemes` |
| Phonemes to elements | rsynth's element table (Holmes, Mattingly and Shearme), 84 elements: formants F1-F3, bandwidths, voicing, aspiration, frication and the parallel amplitudes. Stops become closure, burst and aspiration | `toElements` |
| Lengths | stressed vowels long, secondary between, unstressed short; long vowels a little longer; the last syllable before a pause 1.4× | `toElements` |
| Frames (10 ms) | every parameter slides from element to element. At each boundary the element with the higher rank for that parameter decides how far and how fast (Holmes' method, as rsynth does it), so consonants bend the vowels next to them | `toFrames` |
| Pitch | a line falling over each phrase, stressed vowels raised; the end falls for `.` and `!` and rises for `?` and `,`; moods and voices change the height, swing, speed and breath | `pitch` |
| Sound | at every glottal pulse three damped sines start again (F1, F2, F3; signs +, −, +). Their amplitudes are fitted for each element on the PC, so its spectrum matches a cascade synth's (`assets/v2/gains.json`), and they decay by the formant bandwidths. The hiss is noise, its loudness and colour set per frame | `render` |
| The AY | the voiced sum as volume steps, the hiss as the AY noise or as numbers (below) | `toAudio` |

## 2. Voices and moods

| Voice | Pitch | Swing | Head (formants) | Breath |
|---|---|---|---|---|
| Paul | 118 Hz | 1.0 | 1.00 | 0 |
| Harry | 82 Hz | 0.7 | 0.88 (big head) | 0.05 |
| Betty | 205 Hz | 1.2 | 1.15 | 0.15 |
| Kit | 290 Hz | 1.3 | 1.30 (small head) | 0.10 |

| Mood | Pitch | Swing | Speed | Breath |
|---|---|---|---|---|
| plain | ×1 | ×1 | ×1 | +0 |
| happy | ×1.18 | ×1.6 | ×1.1 | +0 |
| sad | ×0.85 | ×0.35 | ×0.82 | +0.25 |
| angry | ×1.05 | ×1.4 | ×1.15 | +0.1 |

A voice is a handful of numbers. Nothing is stored per voice or per mood.

## 3. How it was measured

`node tools/score2.js '{options}'` says `test/sentences.txt` and scores it: `tools/clarity.py --phones` runs PocketSphinx's phone recogniser (the model comes with `pip install pocketsphinx`) on 40 sentences. It counts how many of the intended phones it hears, in order. One test of the scorer itself: a human reader (LibriVox, from PocketSphinx's own tests) scores 0.55, and 0.52 cut down to the CPC's 7812 Hz. So the CPC's sample rate is not what stops clear speech.

| Voice (all at 7812 Hz unless said) | Phones heard |
|---|---|
| Human | 0.55 (0.52 at 7812 Hz) |
| rsynth, a full Klatt synth | 0.40 at 16 kHz, 0.35 at 7812 Hz |
| v2's frames through a cascade synth | 0.35 |
| v1 (eSpeak allophones) | 0.36 |
| **v2, ideal output** | **0.35** |
| v2, Plus-style AY: 3 channels on the 46-step ladder, hiss mixed in, loudness squeezed | 0.29 |
| v2, ideal output, without the fitted formant amplitudes | 0.27 |
| v2, any-CPC AY: 1 channel (16 steps) + the AY noise on C | 0.22 |

What it showed:

- **The front end and the transitions are right.** The cascade render of v2's frames scores the same as rsynth at the same rate.
- **The CPC-shaped synth is as good as a full one.** Once its formant amplitudes were fitted per element, the damped-sine pulses score the same as the cascade synth and rsynth at this rate (0.35). Without the fitting they score 0.27, and the first version (also without the alternating signs) 0.24.
- **The AY's volume steps are the bottleneck now.** They cost 0.08-0.15:
  - The AY's noise generator costs little (0.02); it's the voiced part that suffers.
  - Two or three channels on the ladder help a little. Squeezing the loudness (lifting quiet frames) helps the three-channel output, not the one-channel. Lowering the gain, starting the formants at different times, and noise shaping at 7812 Hz didn't help.
  - Measured on the voiced signal, one channel gives about 20 dB SNR, two 25 dB and three 29 dB. At 15625 Hz each gains 2-3 dB.
- **The scorer is a harsh, odd listener.** v1 scores as well as rsynth, yet you hear it as not English. The numbers rank changes to the synth; your ears decide.

## 4. Samples (`samples/v2`)

All say "I am so happy to see you. Is that a question? No, it is not." except the moods:

| File | What it is |
|---|---|
| `paul_ideal.wav` | the synth itself, Paul |
| `harry_ideal.wav`, `betty_ideal.wav`, `kit_ideal.wav` | the other voices |
| `paul_plus_ay3.wav` | as a Plus would play it (three channels, the DMA) |
| `paul_rom_ay1.wav` | as any CPC would play it (one channel and the AY noise, the CPU) |
| `mood_happy_ideal.wav`, `mood_sad_ideal.wav`, `mood_angry_ideal.wav` | "I am so happy to see you." in each mood |
| `v1_compare.wav` | v1, for comparison |

## 5. Next

1. **The output stage**, the biggest gain left:
   - On a Plus, play at 15625 Hz (one DMA load per scan line) with the three-channel ladder, and look at the AY's steps around the signal's middle more closely.
   - On any CPC, see whether the CPU can afford two channels.
2. **The Z80 port:**
   - The per-sample work is three phase additions, three lookups in sine × amplitude tables (16 amplitude steps × 256), one table to the volume, one AY write.
   - On the CPU version that's about 95 µs of 128; on the Plus the DMA does the write.
   - Per frame: the transitions, the pitch and the noise.
   - The element table, the fitted gains and the rules are a few K. The front end is NRL's rules (3K, in ROM), plus a dictionary of CMUdict words NRL gets wrong, ranked by how common they are, packed into RAM.
3. **`|COMPILE` and `|SPEAK`:** text to a list of phoneme, length, pitch and flags for games, played straight from ROM with no dictionary.

## 6. Where the data comes from

| File | Source | Licence |
|---|---|---|
| `assets/v2/Elements.def` | rsynth, Nick Ing-Simmons (from Holmes, Mattingly and Shearme's tables) | LGPL 2 (`assets/v2/COPYING.LIB`) |
| `assets/v2/cmudict.dict` | Carnegie Mellon University | BSD-style (`assets/v2/cmudict.LICENSE`) |
| `assets/v2/common-words.txt` | Google Web Trillion Word Corpus subset, by Josh Kaufman | research and personal use; not for commercial use without an LDC licence (`assets/v2/common-words.LICENSE.md`) |
| `assets/v2/gains.json` | made by `tools/synth2.js` (delete it to fit again) | ours |
