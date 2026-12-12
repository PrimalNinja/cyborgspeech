# CPC SPEECH's tools

(c) 2026 Cyborg Unicorn Pty Ltd. Python 3 (numpy, scipy; the `z80` package for the runs:
`pip install z80`), Node, sjasmplus.

## v3

- **build3.py**: builds all of v3 from the source and checks it. `python3 tools/build3.py [--check]`
  - the tables (`v3model.py`) and the rules (`mkrules.js`)
  - the CPC's RAM part, twice, to find its moving bytes
  - `SPEECH3.ROM`, `SAYDATA.ROM`, `SPEECH3.DSK`, `v3test.bin`, and the Next's `../zxn/build/SAY`
  - the test builds `build/test/SPEECH3_C4ONLY.ROM` (bank &C4 only) and
    `build/test/SPEECH3_DIAG.ROM` (the border colour shows each stage: red started, yellow memory
    kept, green the codes made, blue making the voice, cyan playing, magenta memory back, white
    returning)
  - `--check` then runs the three checks below
- **v3model.py**: the Z80's voice on the PC, step for step, and the tables it reads.
  - `python3 tools/v3model.py "text" out.wav [--out=dac|ay3] [--pitch=108]`
  - `python3 tools/v3model.py --tables build/gen`
- **mkrules.js**: `build/gen/rules.inc` alone (the NRL rules as the Z80 reads them). `node tools/mkrules.js`
- **v3check.py**: runs `test/v3test.asm` (the text end and the voice, on their own) in a Z80
  emulator. It checks the codes and samples of each text against `nrl.js` and `v3model.py`, and
  counts the time a sample. `python3 tools/v3check.py ["text" ...]`
- **sayrun.py** (in `../zxn/tools`): runs the Next's `SAY` on a stand-in Next with NextZXOS and hears its DMA.
  `python3 zxn/tools/sayrun.py [--wav=out.wav] [--mhz=3.5] ["text" ...]` (`-h n ...`, `-p ...` as
  `.SAY` takes them)
- **cpc3run.py**: runs `SPEECH3.ROM` (`|CY`, `|CYP`, `|PITCH`) on a stand-in 6128 and hears its AY writes; also its start-up memory test (`CPC3_EXTRA=KB`: 0, 64, ... 512).
  `python3 tools/cpc3run.py [--wav=out.wav] [--64k] ["text" ...]` (`-h n ...`: `|PITCH` first;
  `-p ...`: `|CYP`; `CPC3_SLOT=n`: the ROM in slot n, the data ROM in n + 1; `CPC3_ROM=file`: another build of the ROM (with `build/test/SPEECH3_DIAG.ROM` it lists the border colours); `-sp hhhh`: BASIC's stack at &hhhh). It also says which of &C4-&C7 each command wrote to
- **synth3.py**: the v3 voice as first made on the PC, with CMUdict.
  `python3 tools/synth3.py "text" out.wav [--out=dac|ay3|ay1|ideal]`
- **compare3.py**: scores voices on `test/sentences.txt` with `clarity.py`.

## v1, v2 and shared

- **build.js**, **test.js**: v1's build and its Caprice32 tests.
- **mkspeech.js**: v1's ROM data and `rules.inc`.
- **nrl.js**: the rules on the PC (`node tools/nrl.js "text"`).
- **nrlcheck.js**: checks the rules.
- **mkdsk.js**, **mkide.js**, **mkcpr.js**: a disc, an IDE image, a cartridge.
- **cpcrun.py**: Caprice32's libretro core with ROMs.
- **soundcheck.py**: compares two sounds.
- **speak.js**: v1's sound on the PC.
- **aynoise.py**: the noise the player's write timing adds.
- **synth2.js**, **score2.js**: v2.
- **clarity.py**: how clear, by a recogniser (pocketsphinx).
- **voice.py**: the stand-in eSpeak voice.
