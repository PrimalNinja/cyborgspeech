# cpc3run.py - runs CPC SPEECH 3 (build/SPEECH3.ROM, build/SAYDATA.ROM) on a stand-in CPC 6128 and
# hears it: the AY volumes its player writes. Checks they are tools/v3model.py's voice exactly, each
# sample's three volumes the ladder's for its byte, and that the player writes one sample every
# 128 microseconds (CPC NOPs counted over the first samples: each instruction's T-states rounded up
# to 4, OUT (C),r 4 NOPs).
# (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
#
#   python3 tools/cpc3run.py [--wav=out.wav] ["text" ...]   (no text: four)
#   ("-sp hhhh text": BASIC's stack at &hhhh (&BF00 when not given); "-at hhhh text": the text at &hhhh; "-h n text": |PITCH,n first; "-p HH EH ...": |CYP; CPC3_SLOT=n: the ROM in slot n, the
#   data ROM in n + 1, 10 when not given)
#
# The stand-in (the Python z80 package: pip install z80): 64K of RAM and 64K more (the gate
# array's &7F00 RAM settings &C0, &C4-&C7), upper ROMs by slot (&DF00; SPEECH3.ROM in 10,
# SAYDATA.ROM in 11), the firmware calls the ROM makes (KL CURR SELECTION, TXT OUTPUT) as stubs,
# the PPI and the AY (&F4xx, &F6xx: select, write). The ROM's init is called as the firmware does
# (DE, HL the free memory), then each command with IY its memory, IX its parameters, A their count.
# After each command: main memory &8000-&8DFF (filled with a pattern first) as it was, RAM at
# &C0, this ROM paged, interrupts on; and which of &C4-&C7 it wrote to. At start-up: " xKB Speech
# Memory" said right and every byte of memory as it was (CPC3_EXTRA=KB: the extra memory behind
# &7F, 0 / 64 (the 6128, when not given) ... 512; banks filled with noise). CPC3_ROM=file: another
# build of the ROM (build/test/SPEECH3_C4ONLY.ROM; build/test/SPEECH3_DIAG.ROM: the border's
# colours are listed).
import os, sys, wave
import z80
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import v3model as M
import synth3 as S

ROOT = os.path.join(HERE, '..'); B = os.path.join(ROOT, 'build')
SLOT = int(os.environ.get("CPC3_SLOT", "10"))
TXT_OUTPUT, KL_CURR_SEL, RET_AT = 0xBB5A, 0xB912, 0xBE00

class Cpc:
    def __init__(s, extra=True):
        s.m = m = z80.Z80Machine()
        s.rom = {SLOT: open(os.environ.get('CPC3_ROM') or os.path.join(B, 'SPEECH3.ROM'), 'rb').read(),
                 SLOT + 1: open(os.path.join(B, 'SAYDATA.ROM'), 'rb').read()}
        s.extra = int(os.environ.get('CPC3_EXTRA', '64')) if extra else 0   # KB behind &7F: 0, 64 ... 512
        import random
        rnd = random.Random(7)
        s.banks = {}                         # (block, bank) -> 16K, filled with noise
        for b in range(max(1, s.extra // 64) if s.extra else 0):
            for n in range(4): s.banks[(b, n)] = bytearray(rnd.getrandbits(8) for _ in range(0x4000))
        s.banks0 = {k: bytes(v) for k, v in s.banks.items()}
        s.written = set()                    # the banks written to (block 0's &C4-&C7: 0-3)
        s.main4 = None                       # main RAM's &4000-&7FFF while a bank is in
        s.cur = None                         # the bank in &4000-&7FFF (None: main RAM)
        s.ram_c = bytearray(0x4000)          # RAM under the upper ROM
        s.ramcfg = 0xC0; s.sel = SLOT; s.upper = True
        mem = bytearray(0x10000)
        mem[TXT_OUTPUT:TXT_OUTPUT + 3] = bytes([0xD3, 0xE0, 0xC9])          # out (#E0), a / ret
        mem[KL_CURR_SEL:KL_CURR_SEL + 3] = bytes([0x3E, SLOT, 0xC9])       # ld a, slot / ret
        mem[RET_AT] = 0x76
        mem[0xC000:] = s.rom[SLOT]
        m.set_memory_block(0, bytes(mem))
        s.lost = False; s.border = []
        s.printed = ''; s.porta = 0; s.reg = 0; s.ay = [0] * 16; s.writes = []; s.T = 0; s.nops = None
        m.set_output_callback(s.out); m.set_input_callback(s.inp)

    def out(s, port, val):
        hi = port >> 8; m = s.m
        if port & 0xFF == 0xE0 and hi < 0x7F: s.printed += chr(val) if val >= 32 or val in (10, 13) else ''; return
        if hi == 0xDF:                       # the upper ROM's slot
            if val != s.sel:
                s.sel = val
                m.set_memory_block(0xC000, s.rom.get(val, bytes(0x4000)))
            return
        if hi == 0x7F and (val & 0xC0) == 0x00: s.pen = val; return
        if hi == 0x7F and (val & 0xC0) == 0x40:
            if getattr(s, 'pen', 0) & 0x10: s.border.append(val)
            return
        if hi == 0x7F and (val & 0xC0) == 0xC0:
            if not s.extra: return           # (no extra memory: the setting does nothing)
            if val & 7 not in (0, 4, 5, 6, 7): raise SystemExit('RAM setting %02X: not in the stand-in' % val)
            if s.cur is not None:
                b = bytearray(m.memory[0x4000:0x8000])
                if b != s.banks[s.cur] and s.cur[0] == 0: s.written.add(s.cur[1])
                s.banks[s.cur] = b
            else:
                s.main4 = bytearray(m.memory[0x4000:0x8000])
            if val & 7 == 0:
                s.cur = None; m.set_memory_block(0x4000, bytes(s.main4))
            else:                            # (a block that is not there shows one that is)
                s.cur = (((val >> 3) & 7) % (s.extra // 64), (val & 7) - 4)
                m.set_memory_block(0x4000, bytes(s.banks[s.cur]))
            s.ramcfg = 0xC0 if val & 7 == 0 else val
            return
        if hi == 0xF4: s.porta = val; return
        if hi == 0xF6:
            f = val & 0xC0
            if f == 0xC0: s.reg = s.porta & 15
            elif f == 0x80:
                s.ay[s.reg] = s.porta
                s.writes.append((s.nops, s.reg, s.porta))
            return

    def inp(s, port):
        return 0xFF

    def call(s, addr, a=0, ix=0, iy=0, de=0, hl=0, step_from=None, step_n=0, sp=0xBF00, limit=None):
        m = s.m
        m.sp = sp
        m.set_memory_block(sp, bytes([RET_AT & 255, RET_AT >> 8]))
        m.pc = addr; m.a = a; m.ix = ix; m.iy = iy; m.de = de; m.hl = hl
        m.halted = False
        stepping = False; samples = 0
        while not m.halted:
            if step_from is not None and not stepping and m.pc == step_from:
                stepping = True; s.nops = 0
            if stepping:
                t0 = m.frame_tick
                op = (m.memory[m.pc], m.memory[(m.pc + 1) & 0xFFFF])
                m.ticks_to_stop = 1; m.run()
                dt = (m.frame_tick - t0) % 100000
                s.nops += (dt + 3) // 4
                if op[0] == 0xED and op[1] in (0x41, 0x49, 0x51, 0x59, 0x61, 0x69, 0x71, 0x79):
                    s.nops += 1                 # OUT (C),r: 4 NOPs on a CPC (12 T-states and the I/O wait)
                if s.nops > step_n * 128 + 1000: stepping = False; s.nops = None; step_from = None
            else:
                if step_from is not None:
                    m.set_breakpoint(step_from)
                m.ticks_to_stop = 10 ** 6; m.run()
                if step_from is not None: m.clear_breakpoint(step_from)
                s.T += 1
                if limit and s.T > limit:
                    s.lost = True; break
        return m

    def poke(s, a, b):
        s.m.set_memory_block(a, bytes(b))

def sym(name):
    for l in open(os.path.join(B, 'gen', 'v3cpc.sym')):
        if l.lower().startswith(name.lower() + ':'): return int(l.split('0x')[1], 16)
    raise KeyError(name)

def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    opt = dict(a[2:].split('=', 1) if '=' in a else (a[2:], '1') for a in sys.argv[1:] if a.startswith('--'))
    texts = args or ['Hello, I am your Amstrad.', '-h 140 I can speak higher.', '-p HH EH L OW , W ER L D .',
                     '-at 8100 The text inside the memory it borrows.', '-sp 8C00 The stack inside the memory it borrows.',
                     '-sp 6000 The stack in the middle sixteen K.']
    T = M.tables()
    lad, steps = M.ladder_tables()
    bad = 0
    for t in texts:
        c = Cpc()
        main4 = bytes(c.m.memory[0x4000:0x8000])
        m = c.call(0xC006, de=0x0040, hl=0xABFF)          # init
        if m.hl != 0xABFF or m.de != 0x0040: print('--- init took memory: HL %04X DE %04X' % (m.hl, m.de)); bad += 1
        if c.cur is not None: print('--- init left a bank in'); bad += 1
        kept = bytes(c.m.memory[0x4000:0x8000]) == main4 and all(bytes(c.banks[k]) == v for k, v in c.banks0.items())
        line = '%dKB Speech Memory' % c.extra
        if not kept or line not in c.printed or not m.iff1:
            print('--- start-up: memory %s, said %r (wanted %r), interrupts %s' % ('kept' if kept else 'CHANGED', c.printed, line, 'on' if m.iff1 else 'OFF')); bad += 1
        pitch = 108.0; words = t; at = 0x9010; sp = 0xBF00
        if words.startswith('-sp '):
            sp = int(words.split()[1], 16); words = ' '.join(words.split()[2:])
        if words.startswith('-at '):
            at = int(words.split()[1], 16); words = ' '.join(words.split()[2:])
        if words.startswith('-h '):
            pitch = float(words.split()[1]); words = ' '.join(words.split()[2:])
            c.poke(0x8FF0, [int(pitch) & 255, int(pitch) >> 8])
            c.call(0xC00F, a=1, ix=0x8FF0, iy=0xAC00)      # |PITCH,n
        cmd = 0xC009
        if words.startswith('-p '):
            cmd = 0xC00C; words = words[3:]
        tb = words.encode('latin-1')
        pat = bytes((k * 7 + 3) & 255 for k in range(0x0E00))   # main memory &8000-&8DFF, to see it kept
        c.poke(0x8000, pat)
        c.poke(at, tb); c.poke(0x9000, [len(tb), at & 255, at >> 8]); c.poke(0x8FF0, [0x00, 0x90])
        if 0x8000 <= at < 0x8E00 or 0x8000 <= sp < 0x8E00:
            c.poke(sp, [RET_AT & 255, RET_AT >> 8]); pat = bytes(c.m.memory[0x8000:0x8E00])
        play = sym('v3c_play')
        c.writes = []; c.written = set()
        c.call(cmd, a=1, ix=0x8FF0, iy=0xAC00, step_from=play, step_n=1500, sp=sp, limit=4000)
        left = []
        if c.lost: left.append('NOT BACK (still running after 4000M T-states; PC %04X)' % c.m.pc)
        if c.m.sp != (sp + 2) & 0xFFFF and not c.lost: left.append('SP %04X, not %04X' % (c.m.sp, sp + 2))
        got = bytearray(c.m.memory[0x8000:0x8E00]); exp = bytearray(pat)
        for a in range(max(0x8000, sp - 16), min(0x8E00, sp)):     # (below the caller's SP: its stack, free to use)
            got[a - 0x8000] = exp[a - 0x8000] = 0
        if got != exp: left.append('main memory &8000-&8DFF not put back')
        if not c.m.iff1: left.append('interrupts off')
        if c.ramcfg != 0xC0: left.append('RAM at %02X' % c.ramcfg)
        if c.sel != SLOT: left.append('ROM %d paged' % c.sel)
        if left: bad += 1
        after = '; banks written: ' + ','.join('&C%d' % (4 + k) for k in sorted(c.written)) + '; after: ' + ('; '.join(left) if left else 'main memory, RAM, ROM and interrupts as they were')
        # the samples: each B (9), A (8), C (10) after the mixer's 7
        w = c.writes
        trip = []; times = []
        i = next((k for k, x in enumerate(w) if x[1] == 7), None)
        if i is None:
            print('%r: no sound; printed %r' % (t, c.printed)); continue
        k = i + 1
        while k + 2 < len(w) and (w[k][1], w[k + 1][1], w[k + 2][1]) == (9, 8, 10):
            trip.append((w[k + 1][2], w[k][2], w[k + 2][2])); times.append(w[k][0]); k += 3
        if words.startswith('-p ') or cmd == 0xC00C:
            cs = [{',': 42, '.': 43, '?': 44}[x] if x in ',.?' else M.NRLPH.index(x)
                  for x in words.replace(',', ' , ').replace('.', ' . ').split() if x in ',.?' or x in M.NRLPH]
        else:
            cs = M.codes(words)
        model = M.Voice(T, pitch).render(cs)
        want = [steps[lad[int(x) & 255]] for x in model]
        # (a long text is made and played in parts: each part's end padded with silence to its page)
        z0 = steps[lad[0]]; ii = 0; jj = 0; ok = True; parts = 1; run0 = 0
        while jj < len(want) and ii < len(trip):
            if trip[ii] == want[jj]: ii += 1; jj += 1; run0 = 0
            elif trip[ii] == z0 and run0 < 255: ii += 1; run0 += 1; parts += (run0 == 1)
            else: ok = False; break
        ok = ok and jj == len(want) and all(x == z0 for x in trip[ii:])
        if not ok: bad += 1
        dts = [b - a for a, b in zip(times, times[1:]) if a is not None and b is not None]
        tim = ''
        if dts:
            from collections import Counter
            cn = Counter(dts)
            tim = '; NOPs between samples (first %d): %s' % (len(dts) + 1, ', '.join('%d x%d' % (k2, v) for k2, v in sorted(cn.items())))
        print('%r: %s; %d samples played (the model %d, then %d of silence)%s%s' % (
            t, 'heard exactly' if ok else 'NOT AS THE MODEL', len(trip), len(want), len(trip) - len(want), tim, after))
        if c.printed.strip(): print('--- printed: %r' % c.printed)
        if c.border:
            names = {0x4C: 'red', 0x4A: 'yellow', 0x52: 'green', 0x55: 'blue', 0x53: 'cyan', 0x4D: 'magenta', 0x4B: 'white'}
            print('--- the border: ' + ' '.join(names.get(x, '%02X' % x) for x in c.border))
        if 'wav' in opt and trip:
            lv = [sum(S.AY[x] for x in tr) for tr in trip]
            ww = wave.open(opt['wav'], 'wb'); ww.setnchannels(1); ww.setsampwidth(1); ww.setframerate(7812)
            ww.writeframes(bytes(int(v / 3 * 255) for v in lv)); ww.close()
    sys.exit(1 if bad else 0)

if __name__ == '__main__':
    main()
