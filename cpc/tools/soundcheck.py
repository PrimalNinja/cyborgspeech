# tools/soundcheck.py - the CPC's sound (an emulator's WAV) against tools/speak.js's: the CPC's
# sound taken back to 7812.5 Hz, lined up with the reference, then compared in pieces of 0.2 s
# (each piece's best match near where it should be: the CPC's joins between sounds add a few
# samples). Prints how long each is and how alike each piece is (1 = the same wave).
# (c) 2026 Cyborg Unicorn Pty Ltd
#   python3 tools/soundcheck.py cpc.wav reference.wav [from_seconds]        (numpy)
import sys, wave, numpy as np

def load(f):
    w = wave.open(f)
    n, ch, rate = w.getnframes(), w.getnchannels(), w.getframerate()
    x = np.frombuffer(w.readframes(n), dtype='<i2').astype(np.float64)
    if ch == 2: x = x[0::2] + x[1::2]
    return x, rate

cpc, cr = load(sys.argv[1])
ref, rr = load(sys.argv[2])
t0 = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
period = cr / 7812.5
n = int((len(cpc) / cr - t0) * 7812.5) - 1
s = np.array([cpc[int(t0 * cr + i * period):int(t0 * cr + (i + 1) * period)].mean() for i in range(n)])
# where the speech is: the first and last change
d = np.where(np.abs(np.diff(s)) > 1)[0]
a0, a1 = d[0], d[-1]
d = np.where(np.abs(np.diff(ref)) > 1)[0]
b0, b1 = d[0], d[-1]
print('CPC: %.3f s from %.2f s' % ((a1 - a0) / 7812.5, t0 + a0 / 7812.5))
print('PC : %.3f s' % ((b1 - b0) / 7812.5))
W, lag, out = 1562, a0 - b0, []
for k in range(b0, b1 - W, W):
    r = ref[k:k + W]
    if r.std() < 1: continue
    best = -1
    for dl in range(-60, 61):
        p = k + lag + dl
        if p < 0 or p + W > len(s): continue
        a = s[p:p + W]
        if a.std() < 1: continue
        c = np.corrcoef(a, r)[0, 1]
        if c > best: best, bl = c, dl
    if best > -1:
        out.append(best); lag += bl
print('alike, each 0.2 s: ' + ' '.join('%.2f' % c for c in out))
print('alike, overall: %.2f' % (sum(out) / max(1, len(out))))
