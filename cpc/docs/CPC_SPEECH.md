# How CPC SPEECH works

(c) 2026 Cyborg Unicorn Pty Ltd

## 1. Text to phonemes

- **The rules:** the NRL rules (Elovitz, Johnson, McHugh and Shore, US Naval Research Laboratory, 1976), public domain. There are 329 of them, from `assets/nrl_rules.json`.
- **What a rule is:** `LEFT[MATCH]RIGHT = phonemes`, in groups by first letter.
- **The context classes:**

| Class | Means |
|---|---|
| `#` | one or more vowels |
| `:` | any number of consonants |
| `^` | one consonant |
| `.` | a voiced consonant |
| `+` | E, I or Y |
| `%` | a suffix (ER E ES ED ING ELY) |
| `&` | a sibilant |
| `@` | a consonant that changes a following long U |

- **Backtracking:** `#` and `:` try the most letters first, then fewer, the way the original Perl's regular expressions do. Matching only greedily (as most C versions do) gives a different result for about 8% of words.
- **The compiler:** `tools/nrl.js` turns the rules into 3,085 bytes: 27 group addresses, then each rule as `[left, reversed][match][right][phoneme codes]` with a length byte each.
- **Checked against the Perl original:** `tools/nrlcheck.js` runs them side by side. All 1,902 different words in a test text came out the same.
- **The text first:**
  - capital letters;
  - digits said as words;
  - a space round every other character;
  - spaces squeezed to one.
- **The codes:** there are 41 phonemes (ARPAbet: AA AE AH ... ZH, codes 0-40), then the pauses. A word is one 25 ms gap, a comma 6 and a full stop or question mark 12.

The Z80 code is `src/core.asm`, shared by all three versions. It does the same as `tools/nrl.js`, so `tools/speak.js` makes the same sounds on the PC.

## 2. The sounds

- **Recording the allophones:** `tools/voice.py` has eSpeak NG say each phoneme and cuts it out at the phoneme boundaries eSpeak reports:
  - vowels are said alone;
  - consonants are said between vowels, and the consonant's end is kept (the burst and the release).
- **What the files are:** WAVs, `assets/voice/<pitch>/<PH>.wav` and `assets/voice/<mood>/<pitch>/<PH>.wav`. Replace any of them with a recording of the same sound (any rate, mono) and build again.
- **The encoding** (`tools/mkspeech.js`):
  - 7812.5 Hz, one sample every two scan lines, one byte a sample, 255 ends a sound;
  - each sound is faded in and out over 3 ms, so the joins don't click;
  - no noise shaping: at this rate it only moved the hiss up to 2-4 kHz, where it is heard most;
  - **the Plus and XRAM:** channels A and C get the low 4 bits as their volume, B the high 4 (the CPC Plus DMA player's encoding). The three channels' sum gives 255 uneven levels. The DMA writes all three on the same scan line.
  - **the ROM version:** a byte is a step on a ladder of 46, from all three channels off to all three at 15, each step one channel up by one (the quietest next one).
- **Why the ROM version has the ladder:**
  - The Z80 writes the channels one after another: B 46 µs into each 128 µs sample, A at 83, C at 119. For part of every sample, some channels have their new volume and some their old.
  - With any of 255 mixes, two close levels can be very different mixes, so the in-between is far off. `tools/aynoise.py` puts that noise at -0.2 dB below the speech: as loud as it. That was the white noise in the first build.
  - On the ladder, between two steps every channel moves the same way, so what is heard on the way is between the two. That noise is 19.8 dB below.
- **Added sounds:** the 25 ms gap, and a 30 ms ramp up and down from no sound to the middle level, said at the start and end of everything so it doesn't click.
- **The sizes:**

| Version | Sounds | Size | Where |
|---|---|---|---|
| ROM | 44 | 35,407 bytes | 3 data ROMs |
| Plus | 3 pitches | 7 cartridge pages | `SPCART.BIN` |
| XRAM | 4 moods × 3 pitches | 27 pages, 432K | `SPX/VOICEnn.BIN` |

  No sound crosses the end of a ROM or page.

## 3. The ROM version (the Z80 plays it)

- **The ROM:** a background ROM (type 1). At start-up it takes &8C0 bytes from the top of memory. A command finds them through IY.
- **The memory page (P):** the first page boundary in that area holds:

| Address | What |
|---|---|
| P+&000 | the 4-bit volume table |
| P+&100 | A and C's volume table |
| P+&200 | B's volume table |
| P+&300 | the text |
| P+&400 | the sounds to play |
| P+&500 | the index (each sound's ROM and address) |
| P+&600 | the player, copied there |
| P+&780 | the variables |

- **The data ROMs:** they are in the slots after the code ROM. Each one starts with an empty extension ROM's header, so the firmware leaves it alone.
- **The player** runs from RAM, with the interrupts off. It pages each sound's data ROM in at &C000 (`OUT &DFxx`) and writes the AY through the PPI.
  - **8-bit:** one loop of exactly 128 microseconds (each instruction counted in whole microseconds, as the CPC runs them). It writes B, then A, then C, each volume from its own table (P+&200, P+&100, P+&000).
  - **4-bit:** channel B only, with the step's nearest single volume. Its table is copied over the text (P+&300) when it plays. It's padded with a delay loop to the same 128.
- **The check at start-up:** a small routine in P+&600 pages each data ROM in and reads `SPDATAn` at &C008. A missing one is named, with the slot it should be in.
- **The joins:** between sounds the player looks up the next one, which takes a little under one sample's time.

## 4. The Plus version (the DMA plays it)

- **The DMA program:** three DMA channels, one for each of AY registers 8, 9 and 10. Each runs a ring:

```
REPEAT 4095
LOAD R,volume
NOP                ) x 192: one sample every two scan lines
LOOP
```

- **The thirds:** the ring is cut into three thirds of 64 samples. At the end of each third, channel 0's NOP is an INT instead (and LOOP+INT at the ring's end), so the Z80 is interrupted every 8.2 ms.
  - The other two channels have a NOP there (a LOOP at the end), so all three stay in step.
- **The interrupts:** they use the Plus's IM 2 vectors (IVR `&F0`, the table at P+&F0). The DMA one goes to the handler; the 300-a-second one goes to `&0038` as before, so the firmware and BASIC carry on.
- **The handler** fills the third that has just played from the sound being said:
  - **Checked first:** at `CALL`, the first and last sound pages must start `SPCH` and their page number. If they don't, there are no commands, only a message.
  - **Getting at the cartridge:** it switches the upper ROM on through the gate array setting the firmware keeps in C', and selects the sound's cartridge page with `OUT &DF,128+page`.
  - **Putting it back:** afterwards it puts back the ROM number the firmware keeps at &B8D6, and the gate array as it was.
  - **The cost:** about 2.5 ms of each 8.2 ms, roughly 30% of the Z80.
- **`|SAY`:**
  - turns the text into codes;
  - gives each word a pitch (`intone`);
  - fills all three thirds;
  - starts the DMA, switches to IM 2, and returns.
- **The end:** when the sounds run out, it keeps the volume at 0 for three more thirds. Then it stops the DMA, quietens the AY and goes back to IM 1.
- **The pitches:** a sound in the list is its code + 44 × its pitch (0 low, 1 middle, 2 high). The index has 132 entries of `&DF number, address`.

## 5. The XRAM version

- **The same source:** it's the Plus version built with `-DXRAM`.
- **What changes:** the handler pages the sound's expansion page in at &4000 (`&7F00 + &C4 + (page AND 3) + 8 × (page \ 4)`) instead of a cartridge page, then puts &C0 back.
- **The DMA can only read the main 64K.** So everything the handler touches is above &8000: the rings, the tables, the index, the variables and the handler itself.
- **`dma_go` is up there too:** switching the ASIC's registers in puts them over &4000-&7FFF.
- **The commands** and the rules are at &4000-&53FF (main RAM there whenever BASIC calls a command). BASIC gets up to &3FFF.
- **The moods:** `|MOOD,n` picks one of four 396-byte parts of the index.
  - The stand-in voice's moods are eSpeak's same voice made happy (higher, quicker), sad (lower, slower, quieter) and angry (its croak variant, quicker, louder).
  - Recordings said with feeling will do much more.

## 6. The tests (`node tools/test.js`)

Each version runs in Caprice32 (the libretro core, through `tools/cpcrun.py`). `tools/soundcheck.py` compares its sound with `tools/speak.js`'s render of the same text, in pieces of 0.2 s; a value of 1 means the same wave.

| Test | Result |
|---|---|
| ROM, `\|SAY`, 8-bit | 0.93 |
| ROM, `\|SAYP` | 0.95 |
| ROM, 4-bit | one channel, both sides the same |
| ROM, a data ROM missing | named at start-up |
| Plus, with the tune | 0.87 (the same text rendered without the tune: 0.43) |
| Plus or XRAM with no sounds there | a message, no commands |
| XRAM, happy | 0.83 |
| XRAM, sad | 0.71 |
| XRAM, angry | 0.83 (the happy text against the plain voice: 0.17) |
| XRAM loader | the first 10 voice pages from a disc into the right banks, byte for byte |

- **The 464:** the ROM version also ran on a 464 (BASIC 1.0, the ROMs in 3-6) with `a$="hello":|SAY,@a$`.

## 7. Not done yet

- **Diphones:** each sound is one allophone, cut on its own. Diphones (each phoneme pair's join recorded) would sound much smoother.
  - The XRAM player plays whatever its index points at, so diphones would only need a new index and a new list maker.
  - 41 × 41 pairs at about 100 ms each is around 1.3MB a pitch, so they need a 4MB expansion.
- **Stress:** the NRL rules give no stress. The tune is by word position only.
- **Over 512K:** expansions are addressed the standard way, 32 pages of 16K.

## 8. Using it

None of the built files named here are in the archive: `node tools/build.js` makes them.

### The ROM version

Put `build/SPEECH.ROM` in a slot and `SPDATA1.ROM`, `SPDATA2.ROM`, `SPDATA3.ROM` in the three slots after it (for example 10, 11, 12, 13). On a 464 the firmware starts ROMs 1-7 only, so use 1, 2, 3, 4 there (AMSDOS is 7).

```
|SAY,"Hello, I am your Amstrad."
|SAYP,"HH EH L OW , W ER L D ."
|VOICE,0      4-bit: one AY channel
|VOICE,1      near 8-bit: three channels (the default)
```

- At start-up it checks each data ROM is in its slot. If one isn't, it says which one and where it should be (`** SPDATA2.ROM is not in ROM 012`).
- BASIC 1.0 (the 464) won't take a string in a command: `a$="Hello":|SAY,@a$` works on every CPC.
- `|SAY` returns when it has finished speaking. The interrupts are off while it speaks.
- It takes &8C0 bytes from the top of memory when it starts.
- `build/SPEECH.DSK` has `DEMO.BAS` on it.

### The Plus version

- The sounds go in the cartridge's pages 8-14:
  - `node tools/mkcpr.js system.cpr SPEECH.CPR` keeps your system cartridge's pages and adds them.
  - Use it on a cartridge that takes more than 128K (a C4CPC), or in an emulator.
- `build/SPEECHP.DSK` has `SPEECHP.BIN` and `DEMOP.BAS` on it.
- Without the sounds in the cartridge (a stock 128K cartridge), `SPEECHP.BIN` says so and sets up no commands. Before, it played the other cartridge pages as noise.

```
MEMORY &6FFD:LOAD"SPEECHP.BIN",&7B00:CALL &7B00
|SAY,"text"          returns at once; BASIC carries on while it talks
|SAYP,"phonemes"
|PITCH,n             0 low, 1 middle, 2 high, 3 the tune (the default)
|HUSH                stop now
|TALKING,@t%         t% = 1 while it is talking (t% must exist first: t%=0)
```

- **The tune:** each word is in the middle pitch. The last word before a comma or a question mark goes up, and the last one before a full stop or the end goes down.
- **A second `|SAY`** waits for the first one to finish.
- **`|TALKING`** costs about a tenth of a second, because the firmware looks the name up through every ROM on each call. Don't call it every time round a loop.

### The XRAM version

- **The voice files:** the 6128 Plus with a 512K expansion (576K in all) holds 27 voice pages, 432K. They're in `build/SDX` with `SPEECHX.BAS`, `SPEECHX.BIN` and `DEMOX.BAS`.
- **Where to put them:** they are too big for one floppy.
  - `build/SPEECHX.IMG` is a raw 64MB hard disc image: a partition table and one FAT32 partition, with everything in its top folder. Use it for an X-Mass, a CF or SD card (written with a disc imager) or an emulator's IDE file.
  - `build/SPEECHX.IDE` is the same as FAT16, 32MB.
  - WinAPE's own IDE files are its own format (its `blank.ide`), not a raw image.
  - Or copy the folder to an SD card or an M4.
- **If the voice isn't loaded,** `SPEECHX.BIN` says so and sets up no commands.
- **Loading:** `RUN"SPEECHX.BAS"` loads the voice into the expansion pages, sets up the commands, then runs the demo.

```
MEMORY &3FFF ... (SPEECHX.BAS does it all)
|MOOD,n              0 plain, 1 happy, 2 sad, 3 angry
```

- It has the Plus version's commands as well.
- BASIC gets &0170-&3FFF.
- While it talks, the interrupt puts the RAM back to &C0 each time it has read the voice. So a program can't keep its own bank switched in at &4000 while it talks.
