# Cyborg Speech

© 2026 Cyborg Unicorn Pty Ltd

Text to speech for the Amstrad CPC 6128 and the ZX Spectrum Next. The voice is made as it speaks: no recordings and no word list. Any English text goes through the NRL letter-to-sound rules (329 rules, public domain) to phonemes, and a formant voice (three damped sines on each beat, shaped noise, a short echo) is made from 16K of tables at 7812.5 samples a second, in about 100 NOPs a sample. The same Z80 code, `cpc/src/v3core.asm`, runs on both machines.

| Machine | Files | Played by |
|---|---|---|
| a CPC 6128 with a ROM board | `cpc/build/SPEECH3.ROM`, `cpc/build/SAYDATA.ROM` in the slot after it | the Z80: it makes the voice into the second 64K, then plays it on three AY channels |
| a ZX Spectrum Next | `zxn/build/SAY` in `C:/DOT` | the DMA through the DAC, while the Z80 makes the next part |

The design and the measurements: `cpc/docs/V3.md`. What the two machines play: `cpc/samples/v3z80`.

## On the CPC (SPEECH3.ROM)

Put `cpc/build/SPEECH3.ROM` in a slot and `cpc/build/SAYDATA.ROM` in the slot after it (for example 10 and 11).

```
|CY,"Hello, I am your Amstrad."
|CYP,"HH EH L OW , W ER L D ."
|PITCH,140      the voice's pitch in Hz, 62-250 (0: the usual, 108)
```

- It is for the 6128 with BASIC 1.1.
- The voice is made into the second 64K first (about four fifths of the time it takes to say), then played. A long text is done in parts of up to 7.9 seconds, cut at a pause when there is one.
- It takes no memory for good. For each command, with the interrupts off, it keeps main memory's &8000-&8DFF in bank &C4, works there, and puts it back before the interrupts go on again.
- The second 64K (&C4-&C7) is not kept: each command writes over it. `|PITCH` keeps its setting in the last 4 bytes of &C7.
- `|CY` returns when it has finished. The interrupts are off while it works.
- When the CPC starts it prints " Cyborg Speech 3.0 (c) Cyborg Unicorn" and " xKB Speech Memory": the extra memory behind &7F, up to 512K, tested without changing it. A ROM lister shows the two ROMs as CPC SPEECH 3 and SAYDATA (no commands).
- `cpc/build/SPEECH3.DSK` has `DEMO3.BAS` on it.

## On the Next (SAY)

Copy `zxn/build/SAY` to `C:/DOT` (it is one file: its 8K, then the voice's tables).

```
.SAY Hello, I am your Spectrum Next.
.SAY -p HH EH L OW , W ER L D .
.SAY -h 140 I can speak higher.
```

- CAPS SHIFT + SPACE stops it.
- It runs at 28MHz while it speaks and puts the speed back after. It keeps up at 3.5MHz too.
- It takes three 8K pages from NextZXOS while it speaks and gives them back.

## Building

```
python3 cpc/tools/build3.py [--check]
```

It needs Python 3, Node and sjasmplus (on the PATH, or `SJASMPLUS=its path`). It makes the CPC's two ROMs, the two test builds in `cpc/build/test`, `SPEECH3.DSK`, and the Next's `zxn/build/SAY`. `--check` then runs the checks, which need numpy, scipy and the `z80` package (`pip install z80`). Each tool is described in `cpc/tools/README.md` and `zxn/tools/README.md`.

| Folder | What is in it |
|---|---|
| `cpc/src` | `v3core.asm` (the voice), `v3front.asm` (text to codes), `v3vars.inc`, `speech3.asm` and `v3cpc.asm` (the CPC ROM) |
| `cpc/tools` | the build, the rules compiler, the voice's model on the PC, the disc maker, the checks |
| `cpc/assets` | `nrl_rules.json`, the NRL rules |
| `cpc/demo` | `DEMO3.BAS` |
| `cpc/test` | `v3test.asm` and `sentences.txt`, for the checks |
| `cpc/build` | the ROMs, the disc, the listings and symbols; `gen` the tables and rules as built; `test` the two test builds |
| `cpc/samples` | `v3z80` what the two machines play; `v3` the voice as first made on the PC |
| `cpc/docs` | `V3.md` |
| `zxn/src` | `sayzxn.asm`, the Next's SAY (it takes the voice, the text end and the tables from `cpc`) |
| `zxn/build` | `SAY`, its listing and symbols |
| `zxn/tools` | `sayrun.py`, the check that runs `SAY` |

## The earlier R&D

Two earlier rounds of work led to this voice. They are not part of Cyborg Speech and none of their built files are here; their source, tools, data and samples are kept as the record of that work.

- **Round 1, recorded sounds:** each phoneme played from a recording, in three versions (sideways ROMs on any CPC, the 6128 Plus's cartridge and DMA, a 6128 Plus with a 512K expansion). `cpc/docs/CPC_SPEECH.md` has how it worked and how it was used.
  - `cpc/src/speech.asm`, `speechp.asm`, `core.asm`; `cpc/demo/DEMO.BAS`, `DEMOP.BAS`, `DEMOX.BAS`; `cpc/assets/voice`; `cpc/samples/demo_*.wav`; `cpc/screenshots`.
  - `node cpc/tools/build.js` builds it (it needs ffmpeg as well).
- **Round 2, formant synthesis on the PC:** Holmes' transitions, CMUdict, four voices and moods. It never ran on a CPC. `cpc/docs/V2_SYNTH.md` has the design and the measurements.
  - `cpc/tools/synth2.js`, `score2.js`; `cpc/assets/v2`; `cpc/samples/v2`.
