# synth3.py - CPC SPEECH v3 on the PC: the robot voice made exactly as the Z80 will make it.
# (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
#
#   python3 tools/synth3.py "text" out.wav [--out=dac|ay3|ay1|ideal] [--pitch=108] [--rate=1.0] [--hz=15625]
#   python3 tools/synth3.py --tables build/V3TAB.BIN     the tables the Z80 code reads (later steps)
#
# Everything here is what the Z80 does, in the same whole numbers:
#   - text -> phonemes: CMUdict (with stress) first, the NRL rules (tools/nrl.js) for any word
#     not in it
#   - phonemes -> segments: each phoneme's three formants, their levels, its noise and length
#     (one table, under 1K), stops as closure + burst + aspiration
#   - segments -> frames of 80 samples (10.24 ms): every parameter slides from where it is to the
#     next target over a few frames
#   - frames -> samples, 7812.5 a second (the CPC's two scan lines; the Next's DMA at 875kHz/112):
#     a monotone voice: on each beat (every `period` samples) three decaying sines start again,
#     each read from a sine x level table (32 levels of 1.5 dB, 64 steps a turn), the level
#     dropping each sample by the formant's bandwidth; plus the noise, a 256 sample loop of
#     pre-shaped noise for its kind, through a level table; then a short echo (the metal edge)
#   - samples -> the output: the Next's DAC (8 bits), or the CPC's AY: three channels on the
#     ladder (46 steps) or one channel (16 steps)
import os, sys, re, math, wave, subprocess
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
R = 7812.5                 # samples a second
FRAME = 80                 # samples a frame (10.24 ms)
LEVELS = 32                # formant levels: 0 silent, 31 loudest, 1.5 dB apart
STEP_DB = 1.5
PH_BITS = 6                # 64 steps of a sine turn

# ---------------------------------------------------------------- the phonemes
# kind: V vowel, D diphthong, L liquid / glide, N nasal, F voiceless fricative, Z voiced fricative,
# P voiceless stop, B voiced stop, H aspirate, C affricate
# (F1, F2, F3) Hz, length ms, noise kind
P = {
    'IY': ('V', (290, 2250, 2950), 110), 'IH': ('V', (400, 1950, 2550), 75),
    'EH': ('V', (550, 1800, 2500), 95), 'AE': ('V', (680, 1700, 2450), 120),
    'AA': ('V', (720, 1100, 2450), 120), 'AO': ('V', (590, 880, 2450), 120),
    'AH': ('V', (620, 1200, 2450), 70), 'UH': ('V', (450, 1050, 2250), 80),
    'UW': ('V', (320, 900, 2250), 110), 'ER': ('V', (480, 1350, 1650), 110),
    'AX': ('V', (550, 1400, 2450), 55),
    'EY': ('D', (500, 1850, 2500), (320, 2200, 2900), 170),
    'AY': ('D', (720, 1150, 2450), (380, 2050, 2800), 190),
    'OW': ('D', (560, 950, 2400), (360, 800, 2300), 170),
    'AW': ('D', (720, 1200, 2450), (380, 850, 2300), 190),
    'OY': ('D', (560, 850, 2400), (380, 2000, 2800), 200),
    'L': ('L', (340, 1000, 2800), 65), 'R': ('L', (330, 1150, 1450), 65),
    'W': ('L', (300, 650, 2200), 60), 'Y': ('L', (280, 2150, 3000), 55),
    'M': ('N', (280, 1100, 2200), 70), 'N': ('N', (280, 1600, 2600), 65),
    'NG': ('N', (280, 2100, 2700), 75),
    'S': ('F', (400, 1700, 2600), 110, 'S', 0.55),
    'SH': ('F', (400, 1900, 2500), 120, 'SH', 0.65),
    'F': ('F', (400, 1000, 2400), 100, 'F', 0.20),
    'TH': ('F', (400, 1500, 2500), 95, 'F', 0.16),
    'Z': ('Z', (300, 1700, 2600), 85, 'S', 0.30),
    'ZH': ('Z', (300, 1900, 2500), 85, 'SH', 0.35),
    'V': ('Z', (300, 1000, 2400), 70, 'F', 0.12),
    'DH': ('Z', (300, 1500, 2500), 60, 'F', 0.10),
    'P': ('P', (400, 900, 2300), 60, 'BP', 0.35),
    'T': ('P', (400, 1750, 2650), 60, 'BT', 0.45),
    'K': ('P', (400, 2000, 2500), 65, 'BK', 0.45),
    'B': ('B', (300, 900, 2300), 55, 'BP', 0.20),
    'D': ('B', (300, 1750, 2650), 50, 'BT', 0.25),
    'G': ('B', (300, 2000, 2500), 55, 'BK', 0.25),
    'HH': ('H', None, 70),
    'CH': ('C', (400, 1900, 2500), 130, 'SH', 0.65),
    'JH': ('C', (300, 1900, 2500), 110, 'SH', 0.40),
}
ALIAS = {'WH': 'W', 'NX': 'NG', 'AXR': 'ER', 'EL': 'L', 'EM': 'M', 'EN': 'N', 'DX': 'D', 'Q': 'T', 'UX': 'UW', 'IX': 'IH'}
NOISES = ['S', 'SH', 'F', 'H', 'BT', 'BK', 'BP']
BW = (70, 100, 160)        # the formants' bandwidths, Hz (the first is wider in a nasal)

# ---------------------------------------------------------------- text -> phonemes
_cmu = None
def cmu():
    global _cmu
    if _cmu is None:
        _cmu = {}
        for f in (os.path.join(ROOT, 'assets', 'v2', 'cmudict.dict'),):
            for line in open(f, encoding='latin-1'):
                w = line.split()
                if not w: continue
                word = w[0].lower()
                if '(' in word: continue
                _cmu[word] = w[1:]
    return _cmu

def nrl(words):
    # the NRL rules (tools/nrl.js) for words not in CMUdict; no stress: the first vowel gets it
    out = subprocess.run(['node', os.path.join(HERE, 'nrl.js')] + words, capture_output=True, text=True).stdout.split()
    res = []; cur = []
    for p in out:
        if p.startswith('_'):
            if p == '_WORD' and cur: res.append(cur); cur = []
        else:
            cur.append(p)
    if cur: res.append(cur)
    fixed = []
    for ph in res:
        done = False; o = []
        for p in ph:
            p = ALIAS.get(p, p)
            if P.get(p, ('X',))[0] in 'VD' and not done:
                o.append(p + '1'); done = True
            elif P.get(p, ('X',))[0] in 'VD':
                o.append(p + '0')
            else:
                o.append(p)
        fixed.append(o)
    return fixed

NUM = ['zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine']
def to_phonemes(text):
    # [(phoneme, stress 0/1/2)] with '|' between words and ',' '.' '?' for the pauses
    toks = re.findall(r"[A-Za-z']+|[0-9]|[,.?!;:]", text)
    out = []; missing = []
    words = []
    for t in toks:
        if t.isdigit(): words.append(NUM[int(t)])
        else: words.append(t)
    d = cmu()
    unknown = [w for w in words if w[0].isalpha() and w.lower() not in d]
    got = dict(zip(unknown, nrl(unknown))) if unknown else {}
    for w in words:
        if w in ',;:': out.append((',', 0)); continue
        if w in '.!': out.append(('.', 0)); continue
        if w == '?': out.append(('?', 0)); continue
        ph = d.get(w.lower()) or got.get(w, [])
        for p in ph:
            m = re.match(r'([A-Z]+)([012]?)$', p)
            if not m: continue
            q = ALIAS.get(m.group(1), m.group(1))
            if q in P: out.append((q, int(m.group(2) or 0)))
        out.append(('|', 0))
    return out

# ---------------------------------------------------------------- the levels of a phoneme's formants
def cascade_levels(f, nasal=False):
    # what the cascade synth (tools in IRON NINE, the voice liked) gives at each formant: the
    # glottal pulse's tilt, the three resonators, the pre-emphasis; as the damped sines' start
    # amplitudes (a peak's height times its bandwidth)
    w = lambda hz: 2 * math.pi * hz / 21875.0
    def H(hz):
        z = complex(math.cos(w(hz)), math.sin(w(hz)))
        g = 1 / abs(1 - 0.94 / z)                       # the glottal tilt
        for j, fj in enumerate(f):
            bw = BW[j] * (2.2 if (nasal and j == 0) else 1)
            r = math.exp(-math.pi * bw / 21875.0)
            c = -r * r; b = 2 * r * math.cos(w(fj)); a = 1 - b - c
            g *= abs(a / (1 - b / z - c / (z * z)))
        for fx, bx in ((3400, 250), (4400, 350)):
            r = math.exp(-math.pi * bx / 21875.0)
            c = -r * r; b = 2 * r * math.cos(w(fx)); a = 1 - b - c
            g *= abs(a / (1 - b / z - c / (z * z)))
        g *= abs(1 - 0.9 / z)                            # the pre-emphasis
        return g
    amps = []
    for j, fj in enumerate(f):
        bw = BW[j] * (2.2 if (nasal and j == 0) else 1)
        r = math.exp(-math.pi * bw / R)
        amps.append(H(fj) * 2 * (1 - r))
    return amps

def to_level(a, ref):
    if a <= 0: return 0
    v = LEVELS - 1 + 20 * math.log10(a / ref) / STEP_DB
    return max(0, min(LEVELS - 1, int(round(v))))

# ---------------------------------------------------------------- phonemes -> segments
# a segment: frames, (F1, F2, F3) or None (keep), voice 0..1, noise kind, noise 0..1, nasal
def segments(phs, rate=1.0):
    seg = []
    def fr(ms): return max(1, int(round(ms / rate / (FRAME / R * 1000))))
    for i, (p, st) in enumerate(phs):
        if p == '|': seg.append([fr(15), None, 0, None, 0, 0]); continue
        if p == ',': seg.append([fr(140), None, 0, None, 0, 0]); continue
        if p in '.?': seg.append([fr(260), None, 0, None, 0, 0]); continue
        d = P[p]; k = d[0]
        nxt = None
        for q, _ in phs[i + 1:]:
            if q in P and P[q][0] in 'VD': nxt = P[q]; break
        stressed = st == 1 or st == 2
        if k == 'V':
            seg.append([fr(d[2] * (1.35 if stressed else 0.85) / 0.82), d[1], 1.0 if stressed else 0.8, None, 0, 0])
        elif k == 'D':
            ms = d[3] * (1.25 if stressed else 0.85) / 0.82
            seg.append([fr(ms * 0.45), d[1], 1.0 if stressed else 0.8, None, 0, 0])
            seg.append([fr(ms * 0.55), d[2], 0.95 if stressed else 0.75, None, 0, 0])
        elif k == 'L':
            seg.append([fr(d[2] / 0.82), d[1], 0.6, None, 0, 0])
        elif k == 'N':
            seg.append([fr(d[2] / 0.82), d[1], 0.4, None, 0, 1])
        elif k == 'F':
            seg.append([fr(d[2] / 0.82), d[1], 0, d[3], d[4], 0])
        elif k == 'Z':
            seg.append([fr(d[2] / 0.82), d[1], 0.35, d[3], d[4], 0])
        elif k == 'C':
            seg.append([fr(55 / 0.82), d[1], 0, None, 0, 0])
            seg.append([fr((d[2] - 55) / 0.82), d[1], 0.2 if p == 'JH' else 0, d[3], d[4], 0])
        elif k in 'PB':
            voiced = k == 'B'
            seg.append([fr(d[2] / 0.82), d[1], 0.12 if voiced else 0, None, 0, 0])     # closure
            seg.append([1, d[1], 0.3 if voiced else 0, d[3], d[4] * 1.4, 0])          # burst (one frame)
            if not voiced:
                f = nxt[1] if nxt else d[1]
                seg.append([fr(45 / 0.82), f, 0, 'H', 0.35, 0])                       # aspiration
        elif k == 'H':
            f = nxt[1] if nxt else (500, 1500, 2500)
            seg.append([fr(d[2] / 0.82), f, 0, 'H', 0.5, 0])
    return seg

# ---------------------------------------------------------------- the tables (what the Z80 reads)
def sine_table():
    # [level][step]: signed bytes, level 0 silent; the loudest level peaks at 54 (three of them and
    # the noise stay inside a byte)
    t = np.zeros((LEVELS, 1 << PH_BITS), np.int32)
    for lv in range(1, LEVELS):
        a = 54 * 10 ** (-(LEVELS - 1 - lv) * STEP_DB / 20)
        for s in range(1 << PH_BITS):
            t[lv, s] = int(round(a * math.sin(2 * math.pi * s / (1 << PH_BITS))))
    return t

def noise_tables():
    # 256 sample loops of shaped noise for each kind, peaking near +-60
    from scipy.signal import butter, lfilter
    rng = np.random.RandomState(7)
    out = {}
    top = R / 2 - 60
    bands = {'S': (min(2900, top - 900), min(5500, top)), 'SH': (1900, min(3200, top)), 'F': (900, min(5000, top)),
             'H': (500, min(3300, top)), 'BT': (min(2700, top - 900), min(4500, top)), 'BK': (1500, 2600), 'BP': (300, 1500)}
    for k in NOISES:
        x = rng.uniform(-1, 1, 2048)
        lo, hi = bands[k]
        b, a = butter(2, [lo / (R / 2), min(hi, R / 2 - 30) / (R / 2)], 'band')
        y = lfilter(b, a, x)[1024:1024 + 256]
        y = y / (np.max(np.abs(y)) + 1e-9) * 60
        out[k] = np.round(y).astype(np.int32)
    return out

def noise_level_table():
    # [level][n]: n (a noise sample) scaled by level 0..15 (2 dB steps; 0 silent)
    t = np.zeros((16, 256), np.int32)
    for lv in range(1, 16):
        g = 10 ** (-(15 - lv) * 2 / 20)
        for n in range(256):
            v = n - 256 if n > 127 else n
            t[lv, n] = int(round(v * g))
    return t

# ---------------------------------------------------------------- segments -> frames -> samples
def frames(seg, pitch_hz=108.0):
    # each frame's parameters, sliding to each segment's targets over a few frames, as the Z80
    # does: inc (phase step a sample, 16 bits for 64 steps a turn), level (0-31), decay (level a
    # sample, in 1/256ths), noise kind, noise level (0-15), the beat's length
    ref = None
    out = []
    cur = None
    for s in seg:
        n, f, voice, nk, nl, nasal = s
        if f is not None:
            amps = cascade_levels(f, nasal)
            tot = math.sqrt(sum(a * a for a in amps)) + 1e-9
            amps = [a / tot * (voice ** 0.5 if voice > 0 else 0) for a in amps]
            if nasal: amps = [a * 0.6 for a in amps]
            lv = [to_level(a, 1.0) for a in amps]
            inc = [int(round(fj * 65536 / R)) for fj in f]
            dec = [int(round(256 * (20 * math.log10(math.e) * math.pi * BW[j] * (2.2 if (nasal and j == 0) else 1) / R) / STEP_DB)) for j in range(3)]
        else:
            lv = [0, 0, 0]
            inc = cur['inc'] if cur else [0, 0, 0]
            dec = cur['dec'] if cur else [0, 0, 0]
        nlv = 0
        if nk:
            nlv = max(0, min(15, int(round(15 + 20 * math.log10(nl / 0.65) / 2))))
        tgt = {'inc': inc, 'lv': lv, 'dec': dec, 'nk': nk, 'nl': nlv}
        if cur is None:
            cur = {'inc': list(inc), 'lv': [0, 0, 0], 'dec': list(dec), 'nk': nk, 'nl': 0}
        for k in range(n):
            # formants slide a quarter of the way each frame (about 40 ms to get there); levels a half
            for j in range(3):
                cur['inc'][j] += (tgt['inc'][j] - cur['inc'][j]) // 4 if abs(tgt['inc'][j] - cur['inc'][j]) >= 4 else (tgt['inc'][j] - cur['inc'][j])
                d = tgt['lv'][j] - cur['lv'][j]
                cur['lv'][j] += d // 2 if abs(d) >= 2 else d
                cur['dec'][j] = tgt['dec'][j]
            cur['nk'] = nk if nk else cur['nk']
            d = tgt['nl'] - cur['nl']
            cur['nl'] += d // 2 if abs(d) >= 2 else d
            out.append({'inc': list(cur['inc']), 'lv': list(cur['lv']), 'dec': list(cur['dec']), 'nk': cur['nk'], 'nl': cur['nl']})
    # the beat: monotone, falling a little over the whole (the 104 -> 92 of the IRON NINE voice)
    n = len(out)
    for i, f in enumerate(out):
        hz = pitch_hz * (1.0 - 0.11 * i / max(1, n - 1))
        f['period'] = int(round(R / hz))
    return out

def render(fr, echo=True):
    ST = sine_table(); NT = noise_tables(); NL = noise_level_table()
    sign = (1, -1, 1)
    ph = [0, 0, 0]; lev = [0, 0, 0]
    pcount = 0; nidx = 0
    ring = [0] * 32; rp = 0
    ed = int(round(R * 0.0015))           # the echo: 1.5 ms (12 samples at 7812.5)
    out = []
    for f in fr:
        for k in range(FRAME):
            if pcount == 0:
                pcount = f['period']
                for j in range(3):
                    ph[j] = 0
                    lev[j] = f['lv'][j] << 8
            pcount -= 1
            s = 0
            for j in range(3):
                ph[j] = (ph[j] + f['inc'][j]) & 0xFFFF
                lev[j] = max(0, lev[j] - f['dec'][j])
                s += sign[j] * ST[lev[j] >> 8, ph[j] >> (16 - PH_BITS)]
            if f['nk'] and f['nl']:
                nidx = (nidx + 1) & 255
                s += NL[f['nl'], NT[f['nk']][nidx] & 255]
            if echo:
                # the metal edge: half the sample from 12 samples ago (1.5 ms)
                e = ring[(rp - ed) & 31]
                ring[rp & 31] = s
                rp += 1
                s = s + (e >> 1)
            out.append(max(-128, min(127, s)))
    return np.array(out, np.int32)

# ---------------------------------------------------------------- the outputs
AY = [0, 0.0137, 0.0205, 0.0291, 0.0423, 0.0618, 0.0847, 0.1369, 0.1691, 0.2647, 0.3527, 0.4499, 0.5704, 0.6873, 0.8482, 1.0]
def ay_ladder():
    # 46 steps, all three channels from 0 to 15, each step one channel up one (the quietest next)
    v = [0, 0, 0]; steps = [tuple(v)]
    while v != [15, 15, 15]:
        best = None
        for c in range(3):
            if v[c] < 15:
                w = list(v); w[c] += 1
                lvl = sum(AY[x] for x in w)
                if best is None or lvl < best[0]: best = (lvl, w)
        v = best[1]; steps.append(tuple(v))
    return steps

def to_output(s, kind):
    x = s.astype(float)
    if kind == 'dac' or kind == 'ideal':
        return (x + 128) / 255 * 2 - 1
    if kind == 'ay3':
        steps = ay_ladder(); lv = np.array([sum(AY[c] for c in st) for st in steps])
        target = (x + 128) / 255 * lv[-1]
        idx = np.abs(target[:, None] - lv[None, :]).argmin(1)
        y = lv[idx]
        return (y / lv[-1]) * 2 - 1
    if kind == 'ay1':
        lv = np.array(AY)
        target = (x + 128) / 255
        idx = np.abs(target[:, None] - lv[None, :]).argmin(1)
        return lv[idx] * 2 - 1
    raise SystemExit('--out: dac, ay3, ay1 or ideal')

def save(path, y, rate=R):
    y = y - np.mean(y)
    q = np.clip(np.round(y * 32000 / (np.max(np.abs(y)) + 1e-9)), -32767, 32767).astype('<i2')
    w = wave.open(path, 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(int(round(rate)))
    w.writeframes(q.tobytes()); w.close()

def say(text, kind='dac', pitch=108.0, rate=1.0, echo=True):
    phs = to_phonemes(text)
    fr = frames(segments(phs, rate), pitch)
    return to_output(render(fr, echo), kind)

if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    opt = dict(a[2:].split('=', 1) if '=' in a else (a[2:], '1') for a in sys.argv[1:] if a.startswith('--'))
    text, out = args[0], args[1]
    if opt.get('hz') == '15625':
        R = 15625.0; FRAME = 160          # the Next can afford twice the rate: one DMA byte a scan line
    y = say(text, opt.get('out', 'dac'), float(opt.get('pitch', 108)), float(opt.get('rate', 1.0)), opt.get('echo', '1') != '0')
    save(out, y)
    print(out, '%.2f s' % (len(y) / R))
