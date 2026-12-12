# tools/aynoise.py - how much noise the ROM version's write timing adds: the sounds played as the
# Z80 plays them (B written 46 us into each 128 us sample, A at 83, C at 119) against the same
# played with all three written at once, in the band heard (80-3900 Hz), as a signal to noise
# ratio. Higher is cleaner.
# (c) 2026 Cyborg Unicorn Pty Ltd
#   python3 tools/aynoise.py           the ROM data (the ladder)
#   python3 tools/aynoise.py plus      the Plus's bytes (any of 255 mixes) as if the Z80 played them
import sys, os, json, numpy as np
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
AMP = np.array([0, 836, 1212, 1773, 2619, 3875, 5397, 8823, 10392, 16706, 23339, 29292, 36969, 46421, 55195, 65535]) / 65535.
J = json.load(open(os.path.join(ROOT, 'build', 'gen', 'speech.json')))
trip = []
if len(sys.argv) > 1 and sys.argv[1] == 'plus':
    cart = open(os.path.join(ROOT, 'build', 'SPCART.BIN'), 'rb').read()
    for s in J['plus'][44:88]:                      # the middle pitch
        a = (s['page'] - J['cart_first']) * 16384 + s['addr'] - 0xC000
        while cart[a] != 255: trip.append((cart[a] & 15, cart[a] >> 4, cart[a] & 15)); a += 1
else:
    roms = [open(os.path.join(ROOT, 'build', 'SPDATA%d.ROM' % (k + 1)), 'rb').read() for k in range(J['roms'])]
    for s in J['sounds']:
        r, a = roms[s['rom']], s['addr'] - 0xC000
        while r[a] != 255: trip.append(tuple(J['ladder'][r[a]])); a += 1
t = np.array(trip)
def play(times):
    y = 0
    for ch, at in zip(range(3), times):
        s = np.repeat(AMP[t[:, ch]], 128)
        y = y + (np.concatenate([np.full(at, s[0]), s[:-at]]) if at else s)
    return y
cpu, once = play((83, 46, 119)), play((0, 0, 0))
f = np.fft.rfftfreq(len(once), 1e-6); band = (f > 80) & (f < 3900)
fo = np.fft.rfft(once - once.mean())
best = -99
for d in range(0, 129, 4):                         # the Z80's is a little later: line them up
    sh = np.concatenate([np.full(d, once[0]), once[:-d]]) if d else once
    fs_ = np.fft.rfft(sh - sh.mean())[band]
    fc = np.fft.rfft(cpu - cpu.mean())[band]
    best = max(best, 10 * np.log10(np.sum(abs(fs_) ** 2) / np.sum(abs(fc - fs_) ** 2)))
print('%d samples: the write timing adds noise %.1f dB below the speech' % (len(t), best))
