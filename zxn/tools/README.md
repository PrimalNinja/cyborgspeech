# Cyborg Speech on the Next: its tools

© 2026 Cyborg Unicorn Pty Ltd. Python 3 (numpy, scipy, and the `z80` package: `pip install z80`).

- **sayrun.py**: runs `zxn/build/SAY` on a stand-in ZX Spectrum Next with NextZXOS and hears what its DMA sends to the DAC. It checks the sound is `cpc/tools/v3model.py`'s voice exactly, with no gap, and that the command leaves the machine as it found it.
  `python3 zxn/tools/sayrun.py [--wav=out.wav] [--mhz=3.5] ["text" ...]` (`-h n ...`, `-p ...` as `.SAY` takes them)
- **Building:** `python3 cpc/tools/build3.py` makes `zxn/build/SAY` from `zxn/src/sayzxn.asm` along with the CPC's ROMs; `--check` runs `sayrun.py` too.
