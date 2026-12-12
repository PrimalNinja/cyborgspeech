# v3check.py - runs the Z80 voice (src/v3front.asm and src/v3core.asm, in test/v3test.asm) in a
# Z80 emulator (the Python z80 package: pip install z80) and checks, for each text, that its codes
# are tools/nrl.js's and its samples tools/v3model.py's, byte for byte.
# Also counts its time: Z80 T-states, and CPC NOPs (each step rounded up to 4 T-states, as the
# CPC's gate array stretches them; the emulator steps a DD/FD prefix on its own, so this is a close
# estimate, not exact).
# (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
#
#   python3 tools/v3check.py ["text" ...]        (no text: test/sentences.txt)
#   needs build/v3test.bin and build/gen/v3data.bin (tools/build3.sh makes them)
import os, sys
import z80
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import v3model as M

ROOT = os.path.join(HERE, '..')
B = os.path.join(ROOT, 'build')

def run(text, nops=False):
    m = z80.Z80Machine()
    mem = bytearray(65536)
    code = open(os.path.join(B, 'v3test.bin'), 'rb').read()
    data = open(os.path.join(B, 'gen', 'v3data.bin'), 'rb').read()
    mem[0x4000:0x4000 + len(code)] = code
    mem[0xC000:0xC000 + len(data)] = data
    t = text.encode('latin-1')[:250]
    mem[0x3000:0x3000 + len(t)] = t                     # the text, its descriptor, IX's word
    mem[0x2FF4:0x2FF7] = bytes([len(t), 0x00, 0x30])
    mem[0x2FF0:0x2FF2] = bytes([0xF4, 0x2F])
    m.set_memory_block(0, bytes(mem))
    m.pc = 0x4000
    got = bytearray()
    def out(port, value):
        if port & 255 == 0x99: got.append(value)
    m.set_output_callback(out)
    ticks = 0; cpc = 0
    if nops:
        while not m.halted:
            t0 = m.frame_tick if hasattr(m, 'frame_tick') else 0
            m.ticks_to_stop = 1
            m.run()
            dt = (m.frame_tick - t0) % 100000     # (its counter goes round at 100000)
            ticks += dt; cpc += (dt + 3) // 4
    else:
        while not m.halted:
            m.ticks_to_stop = 10 ** 7
            m.run()
    codes = []
    for a in range(0xB400, 0xB600):
        if m.memory[a] == 255: break
        codes.append(m.memory[a])
    return bytes(got), ticks, cpc, codes

if __name__ == '__main__':
    txt = sys.argv[1:] or [l.strip() for l in open(os.path.join(ROOT, 'test', 'sentences.txt')) if l.strip()]
    T = M.tables()
    bad = 0; n = 0
    for i, t in enumerate(txt):
        cs = M.codes(t)
        want = bytes(int(x) & 255 for x in M.Voice(T).render(cs))
        got, ticks, cpc, zc = run(t, nops=(i == 0))
        n += 1
        if zc != cs:
            bad += 1
            print('CODES DIFFER: %r: Z80 %s, nrl.js %s' % (t, zc, cs))
        elif got != want:
            bad += 1
            k = next((j for j in range(min(len(got), len(want))) if got[j] != want[j]), min(len(got), len(want)))
            print('DIFFERS: %r: %d samples (model %d), first difference at %d' % (t, len(got), len(want), k))
        if i == 0:
            print('%r: %d samples, %.1f T-states a sample, %.1f CPC NOPs a sample (128 is real time)' % (t, len(got), ticks / len(got), cpc / len(got)))
    print('v3check: %d of %d the same as the model' % (n - bad, n))
    sys.exit(1 if bad else 0)
