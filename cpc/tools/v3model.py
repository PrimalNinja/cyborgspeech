# v3model.py - CPC SPEECH v3: the Z80's voice, step for step, on the PC; and the tables it reads.
# (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
#
#   python3 tools/v3model.py "text" out.wav [--out=dac|ay3] [--pitch=108]   speak, as the Z80 does
#   python3 tools/v3model.py --tables build/gen                             v3tab.inc, v3data.bin,
#                                                                           v3tab.json
#   python3 tools/v3model.py --samples "text" out.bin                       the Z80's sample bytes
#                                                                           (signed), for checking
#
# This is tools/synth3.py made into what a Z80 can do in about 100 NOPs a sample, and nothing in
# it is floating point once the tables are made: the Z80 code (src/v3core.asm) must give exactly
# these samples (tools/v3check.py runs it and compares). Where it differs from synth3.py:
#   - the phonemes come from the NRL rules alone (tools/nrl.js, src/core.asm); the first vowel of
#     each word is stressed
#   - a sine turn is 256 steps and the phase is 8 bits, starting again at 0 on each beat (the
#     formants land on 30 Hz steps)
#   - the formants' levels fall by a table (E: levels lost since the beat), looked up every 4
#     samples (and at each beat)
#   - the noise loop moves on every sample; the echo is read from the same index
#   - the pitch falls in whole samples, evenly over the utterance
import os, sys, math, json, subprocess, wave
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import synth3 as S

R = 7812.5
FRAME = 80
ECHO = 12                    # samples (1.5 ms)
SINE_PEAK = 54
EMAX = 128                   # an E table's length: a beat is at most 127 samples (pitch >= 62 Hz)

# the NRL rules' codes (tools/nrl.js): 0-15 vowels, 16-40 consonants, 41-44 the pauses
NRLPH = ['AA', 'AE', 'AH', 'AO', 'AW', 'AX', 'AY', 'EH', 'ER', 'EY', 'IH', 'IY', 'OW', 'OY', 'UH', 'UW',
         'B', 'CH', 'D', 'DH', 'F', 'G', 'HH', 'JH', 'K', 'L', 'M', 'N', 'NX', 'P', 'R', 'S', 'SH', 'T', 'TH', 'V',
         'W', 'WH', 'Y', 'Z', 'ZH']
PH_WORD, PH_COMMA, PH_STOP, PH_ASK = 41, 42, 43, 44
NVOWEL = 16
NOISE_KINDS = S.NOISES       # kind 1.. = S, SH, F, H, BT, BK, BP (0: keep the one there is)

def fr(ms):
    return max(1, int(round(ms / (FRAME / R * 1000))))

def nlevel(n):
    return max(0, min(15, int(round(15 + 20 * math.log10(n / 0.65) / 2)))) if n > 0 else 0

def decs():
    # each formant's fall a sample, in 1/256 levels: F1, F1 nasal, F2, F3
    d = lambda bw: int(round(256 * (20 * math.log10(math.e) * math.pi * bw / R) / S.STEP_DB))
    return [d(S.BW[0]), d(S.BW[0] * 2.2), d(S.BW[1]), d(S.BW[2])]

def levels(f, voice, nasal):
    if f is None or voice <= 0: return [0, 0, 0]
    amps = S.cascade_levels(f, nasal)
    tot = math.sqrt(sum(a * a for a in amps)) + 1e-9
    amps = [a / tot * voice ** 0.5 for a in amps]
    if nasal: amps = [a * 0.6 for a in amps]
    return [S.to_level(a, 1.0) for a in amps]

def incs(f):
    return [int(round(x * 256 / R)) for x in f]

# ---------------------------------------------------------------- the segment table
# a segment, 14 bytes: frames (stressed), frames (not), flags, F1-F3 levels (stressed), F1-F3
# levels (not), F1-F3 steps, noise kind, noise level.
# flags: 1 nasal (F1's wider fall), 2 the next vowel's formants (aspiration), 4 keep the formants
# (a pause), 128 the phoneme's last segment
SEGLEN = 14
SEGIDX = 24                  # where the segment index is in v3data.bin
F_NASAL, F_NEXT, F_KEEP, F_LAST = 1, 2, 4, 128

def phoneme_segments(name):
    # [(frames_s, frames_u, flags, lv_s, lv_u, f, nk, nl)]
    if name == 'WH': name = 'W'
    if name == 'NX': name = 'NG'
    d = S.P[name]; k = d[0]
    out = []
    def seg(fs, fu, flags, f, vs, vu, nk=None, nl=0.0, nasal=False):
        out.append((fs, fu, flags | (F_NASAL if nasal else 0), levels(f, vs, nasal), levels(f, vu, nasal),
                    f, (NOISE_KINDS.index(nk) + 1) if nk else 0, nlevel(nl)))
    if k == 'V':
        seg(fr(d[2] * 1.35 / 0.82), fr(d[2] * 0.85 / 0.82), 0, d[1], 1.0, 0.8)
    elif k == 'D':
        ms_s = d[3] * 1.25 / 0.82; ms_u = d[3] * 0.85 / 0.82
        seg(fr(ms_s * 0.45), fr(ms_u * 0.45), 0, d[1], 1.0, 0.8)
        seg(fr(ms_s * 0.55), fr(ms_u * 0.55), 0, d[2], 0.95, 0.75)
    elif k == 'L':
        seg(fr(d[2] / 0.82), fr(d[2] / 0.82), 0, d[1], 0.6, 0.6)
    elif k == 'N':
        seg(fr(d[2] / 0.82), fr(d[2] / 0.82), 0, d[1], 0.4, 0.4, nasal=True)
    elif k == 'F':
        seg(fr(d[2] / 0.82), fr(d[2] / 0.82), 0, d[1], 0, 0, d[3], d[4])
    elif k == 'Z':
        seg(fr(d[2] / 0.82), fr(d[2] / 0.82), 0, d[1], 0.35, 0.35, d[3], d[4])
    elif k == 'C':
        v = 0.2 if name == 'JH' else 0
        seg(fr(55 / 0.82), fr(55 / 0.82), 0, d[1], 0, 0)
        seg(fr((d[2] - 55) / 0.82), fr((d[2] - 55) / 0.82), 0, d[1], v, v, d[3], d[4])
    elif k in 'PB':
        b = k == 'B'
        seg(fr(d[2] / 0.82), fr(d[2] / 0.82), 0, d[1], 0.12 if b else 0, 0.12 if b else 0)
        seg(1, 1, 0, d[1], 0.3 if b else 0, 0.3 if b else 0, d[3], d[4] * 1.4)
        if not b:
            seg(fr(45 / 0.82), fr(45 / 0.82), F_NEXT, d[1], 0, 0, 'H', 0.35)
    elif k == 'H':
        seg(fr(d[2] / 0.82), fr(d[2] / 0.82), F_NEXT, (500, 1500, 2500), 0, 0, 'H', 0.5)
    return out

def pause_segments(code):
    n = {PH_WORD: fr(15), PH_COMMA: fr(140), PH_STOP: fr(260), PH_ASK: fr(260)}[code]
    return [(n, n, F_KEEP, [0, 0, 0], [0, 0, 0], None, 0, 0)]

def segment_table():
    # the bytes of every code's segments, and each code's offset
    body = []; offs = []
    for code in range(45):
        offs.append(len(body))
        segs = pause_segments(code) if code >= PH_WORD else phoneme_segments(NRLPH[code])
        for i, (fs, fu, fl, ls, lu, f, nk, nl) in enumerate(segs):
            if i == len(segs) - 1: fl |= F_LAST
            inc = incs(f) if f else [0, 0, 0]
            body += [fs, fu, fl] + ls + lu + inc + [nk, nl]
    return bytes(body), offs

# ---------------------------------------------------------------- the sample tables
def sine256():
    t = np.zeros((32, 256), np.int32)
    for lv in range(1, 32):
        a = SINE_PEAK * 10 ** (-(31 - lv) * S.STEP_DB / 20)
        for s in range(256):
            t[lv, s] = int(round(a * math.sin(2 * math.pi * s / 256)))
    return t

def noise_loops():
    S.R = R
    nt = S.noise_tables()
    return [np.zeros(256, np.int32)] + [nt[k] for k in NOISE_KINDS]   # kind 0: silence

def etables():
    # E[k][t]: the levels a formant has lost t samples into the beat
    out = []
    for dc in decs():
        out.append([min(63, -((-t * dc) // 256)) for t in range(EMAX)])
    return out

def ladder_tables():
    # the AY ladder (synth3.ay_ladder): a sample byte (signed) -> its step, and each step's A, B, C
    steps = S.ay_ladder()
    lv = np.array([sum(S.AY[c] for c in st) for st in steps])
    idx = []
    for b in range(256):
        x = b - 256 if b > 127 else b
        target = (x + 128) / 255 * lv[-1]
        idx.append(int(np.abs(target - lv).argmin()))
    return idx, steps

def tables():
    return {'sine': sine256(), 'noise': noise_loops(), 'nl': S.noise_level_table(), 'e': etables(),
            'seg': segment_table(), 'decs': decs()}

# ---------------------------------------------------------------- text -> codes
def codes(text):
    out = subprocess.run(['node', os.path.join(HERE, 'nrl.js'), text], capture_output=True, text=True).stdout.split()
    names = NRLPH + ['_WORD', '_COMMA', '_STOP', '_ASK']
    return [names.index(p) for p in out]

# ---------------------------------------------------------------- codes -> samples (the Z80's way)
def s8(v):
    v &= 255
    return v - 256 if v > 127 else v

class Voice:
    def __init__(self, T, pitch=108.0):
        self.T = T
        self.p0 = int(round(R / pitch))
        self.span = int(round(R / (pitch * 0.89))) - self.p0

    def segs(self, cs):
        # every segment in order, with its targets, as the Z80's frame code finds them
        body, offs = self.T['seg']
        out = []; first = True
        for i, c in enumerate(cs):
            if c == PH_WORD: first = True
            stressed = False
            if c < NVOWEL:
                stressed = first; first = False
            o = offs[c]
            while True:
                b = body[o:o + SEGLEN]; o += SEGLEN
                n = b[0] if stressed else b[1]
                lv = list(b[3:6]) if stressed else list(b[6:9])
                inc = list(b[9:12])
                if b[2] & F_NEXT:
                    for c2 in cs[i + 1:]:
                        if c2 < NVOWEL:
                            inc = list(body[offs[c2] + 9:offs[c2] + 12]); break
                out.append({'n': n, 'fl': b[2], 'lv': lv, 'inc': inc, 'nk': b[12], 'nl': b[13]})
                if b[2] & F_LAST: break
        return out

    def frames(self, cs):
        sg = self.segs(cs)
        total = sum(s['n'] for s in sg)
        cur = None; acc = 0; period = self.p0; i = 0
        for s in sg:
            if cur is None:
                cur = {'inc': list(s['inc']) if not s['fl'] & F_KEEP else [0, 0, 0], 'lv': [0, 0, 0], 'nk': 0, 'nl': 0}
            inc = cur['inc'] if s['fl'] & F_KEEP else s['inc']
            for k in range(s['n']):
                for j in range(3):
                    d = inc[j] - cur['inc'][j]
                    cur['inc'][j] += (d >> 2) if abs(d) >= 4 else d
                    d = s['lv'][j] - cur['lv'][j]
                    cur['lv'][j] += (d >> 1) if abs(d) >= 2 else d
                if s['nk']: cur['nk'] = s['nk']
                d = s['nl'] - cur['nl']
                cur['nl'] += (d >> 1) if abs(d) >= 2 else d
                if i > 0 and total > 1:
                    acc += self.span
                    while acc >= total - 1:
                        acc -= total - 1; period += 1
                i += 1
                yield {'inc': list(cur['inc']), 'lv': list(cur['lv']), 'nk': cur['nk'], 'nl': cur['nl'],
                       'e1': 1 if s['fl'] & F_NASAL else 0, 'period': period}

    def render(self, cs):
        # as src/v3core.asm: a frame is 20 groups of 4 samples; at each group the formants'
        # levels are found again (the level at the beat less E at the next sample's place in the
        # beat); before each sample the beat counter goes down, and at 0 a beat starts (the
        # phases 0, the levels the frame's)
        T = self.T
        ST = T['sine']; NT = T['noise']; NL = T['nl']; E = T['e']
        ph = [0, 0, 0]; lb = [0, 0, 0]; lvl = [0, 0, 0]
        c = 1; perl = 0; e = 0
        ring = [0] * 256
        out = []
        for F in self.frames(cs):
            et = [E[F['e1']], E[2], E[3]]
            for g in range(FRAME // 4):
                tt = perl + 1 - c
                lvl = [max(0, lb[j] - et[j][tt]) for j in range(3)]
                for k in range(4):
                    c -= 1
                    if c == 0:
                        c = perl = F['period']; ph = [0, 0, 0]; lb = list(F['lv']); lvl = list(lb)
                    echo = ring[(e - ECHO) & 255] >> 1
                    a = NL[F['nl'], NT[F['nk']][e] & 255]
                    for j, sg in ((0, 1), (1, -1), (2, 1)):
                        ph[j] = (ph[j] + F['inc'][j]) & 255
                        a += sg * ST[lvl[j], ph[j]]
                    a = s8(a)
                    ring[e] = a
                    out.append(s8(a + echo))
                    e = (e + 1) & 255
        return np.array(out, np.int32)

def to_output(s, kind):
    return S.to_output(s, 'dac' if kind == 'dac' else kind)

def say(text, kind='dac', pitch=108.0):
    v = Voice(tables(), pitch)
    return to_output(v.render(codes(text)), kind)

# ---------------------------------------------------------------- the tables for the Z80
def write_tables(gen):
    os.makedirs(gen, exist_ok=True)
    T = tables()
    body, offs = T['seg']
    lad, steps = ladder_tables()
    # v3data.bin (16K: a CPC data ROM as it is; the Next's dot command reads it into two pages):
    #   0-3   a CPC background ROM's header (SAYDATA, no commands), "S3DT" and 1 (the format)
    #         at V3_SIG; each code's first segment at V3_SEGIDX (45 words: offsets from the
    #         start), then the segments (14 bytes each)
    #   then the page-aligned tables (each 256 bytes):
    #   4      the zero page (sine level 0, noise level 0, noise kind 0)
    #   5-35   sine levels 1-31 (signed, 256 steps a turn)
    #   36-50  noise levels 1-15: [n] = n (signed) scaled
    #   51-57  noise kinds 1-7 (signed 256-sample loops)
    #   58-59  E tables: F1 at 0, F1 nasal at 128 | F2 at 0, F3 at 128
    #   60     the AY ladder: a sample byte (signed) -> its step (0-45)
    #   61     each step's volumes: A at 0, B at 64, C at 128
    #   the rest 0, to 16K
    # a background ROM's header, so a CPC (and a ROM lister) finds a ROM called SAYDATA with no
    # commands, whose start does nothing: type 1, mark 3; the names at &C00B; jp &C009 (scf, ret)
    head = bytearray([1, 3, 0, 0, 0x0B, 0xC0, 0xC3, 0x09, 0xC0, 0x37, 0xC9])
    head += b'SAYDAT' + bytes([ord('A') | 0x80, 0])         # &C00B: the names, then 0
    sig = len(head)
    head += b'S3DT' + bytes([1])                            # the signature, the format
    head += bytes(SEGIDX - len(head))
    seg0 = len(head) + 90
    for o in offs: head += (seg0 + o).to_bytes(2, 'little')
    head += body
    npre = (len(head) + 255) // 256
    head += bytes(npre * 256 - len(head))
    pages = [bytes(256)]
    for lv in range(1, 32): pages.append(bytes(int(v) & 255 for v in T['sine'][lv]))
    for lv in range(1, 16): pages.append(bytes(int(v) & 255 for v in T['nl'][lv]))
    for k in range(1, 8): pages.append(bytes(int(v) & 255 for v in T['noise'][k]))
    e = T['e']
    pages.append(bytes(e[0] + e[1])); pages.append(bytes(e[2] + e[3]))
    pages.append(bytes(lad))
    p = bytearray(256)
    for i, st in enumerate(steps):
        p[i] = st[0]; p[64 + i] = st[1]; p[128 + i] = st[2]
    pages.append(bytes(p))
    data = bytes(head) + b''.join(pages)
    assert len(data) <= 16384, 'v3data.bin must fit a 16K ROM'
    data += bytes(16384 - len(data))
    open(os.path.join(gen, 'v3data.bin'), 'wb').write(data)
    z = npre
    L = ['; build/gen/v3tab.inc - made by tools/v3model.py: where things are in v3data.bin (pages from',
         '; its start, which is at page V3D)',
         'V3_SIG EQU %d         ; (bytes) "S3DT", the format' % sig,
         'V3_SEGIDX EQU %d      ; (bytes) each code\'s first segment: 45 words, offsets from the start' % SEGIDX,
         'V3_ZERO EQU %d' % z, 'V3_SINE EQU %d          ; + level (level 0 is the zero page)' % z,
         'V3_NL EQU %d          ; + level (1-15)' % (z + 31),
         'V3_NK EQU %d          ; + kind (1-7)' % (z + 46),
         'V3_E1 EQU %d          ; F1 at 0, F1 nasal at 128' % (z + 54), 'V3_E23 EQU %d         ; F2 at 0, F3 at 128' % (z + 55),
         'V3_LADDER EQU %d' % (z + 56), 'V3_STEPS EQU %d' % (z + 57),
         'V3_SIZE EQU %d' % len(data),
         'V3_FRAME EQU %d' % FRAME, 'V3_ECHO EQU %d' % ECHO, 'V3_SEGLEN EQU %d' % SEGLEN]
    open(os.path.join(gen, 'v3tab.inc'), 'w').write('\n'.join(L) + '\n')
    json.dump({'used': len(head) + len(pages) * 256, 'segbytes': len(body), 'decs': T['decs']}, open(os.path.join(gen, 'v3tab.json'), 'w'), indent=1)
    print('v3model: %s: v3data.bin (%d of 16384 bytes used)' % (gen, len(head) + len(pages) * 256))

if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    opt = dict(a[2:].split('=', 1) if '=' in a else (a[2:], '1') for a in sys.argv[1:] if a.startswith('--'))
    if 'tables' in opt:
        write_tables(args[0] if args else os.path.join(HERE, '..', 'build', 'gen'))
    elif 'samples' in opt:
        v = Voice(tables(), float(opt.get('pitch', 108)))
        open(args[1], 'wb').write(bytes(int(x) & 255 for x in v.render(codes(args[0]))))
    else:
        y = say(args[0], opt.get('out', 'dac'), float(opt.get('pitch', 108)))
        S.save(args[1], y)
        print(args[1], '%.2f s' % (len(y) / R))
