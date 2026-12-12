# sayrun.py - runs the Next's dot command (zxn/build/SAY) on a stand-in ZX Spectrum Next with
# NextZXOS, and hears it: what its DMA would send to the DAC, sample by sample, at 7812.5 a second.
# Checks that what is heard is cpc/tools/v3model.py's voice exactly (no gap, nothing late: the Z80 keeps
# ahead of the DMA), and that the command left the machine as it found it.
# (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
#
#   python3 zxn/tools/sayrun.py [--wav=out.wav] [--mhz=28|3.5] ["text" ...]   (no text: three)
#
# The stand-in (the Python z80 package: pip install z80):
#   - slots at entry: 0 a stand-in esxDOS ROM (rst 8, rst #10, rst #18 trap to here through
#     ports), 1 the dot command's first 8K, 2-7 BASIC's pages; PC #2000, HL the arguments, SP
#     BASIC's with a HALT to return to
#   - esxDOS: M_GETHANDLE, F_READ (the file after its first 8K), M_P3DOS IDE_BANK (8K pages)
#   - the NextRegs through #243B / #253B: slots 0-7 (#50-#57) map pages, #07 the CPU speed
#   - the DMA (port #6B): the program the command sends, the position read; while it is on, a
#     byte is read from the ring every 1 / 7812.5 s (the T-states at the CPU's speed) - the sound
#   (--mhz=3.5 keeps the CPU at 3.5MHz whatever #07 says: to see whether it would keep up)
import os, sys, wave
import z80
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'cpc', 'tools'))    # <--- CHANGED: v3model.py is in cpc/tools
import v3model as M

ROOT = os.path.join(HERE, '..')
ROMPG, DOTPG = 254, 253
BASIC_SLOTS = [10, 11, 4, 5, 0, 1]
BASIC_SP, RET_AT, ELINE = 0xFF40, 0xFF50, 0x5D00

class Next:
    def __init__(s, path, cmdline, mhz=None):
        s.file = open(path, 'rb').read(); s.filepos = 0x2000
        s.pages = {}
        rom = bytearray(0x2000)
        rom[0x08:0x0B] = bytes([0xD3, 0xE7, 0xC9])     # rst 8: out (#E7), a / ret
        rom[0x10:0x13] = bytes([0xD3, 0xE6, 0xC9])     # rst #10
        rom[0x18:0x1B] = bytes([0xD3, 0xE9, 0xC9])     # rst #18 (dw after it)
        rom[0x38:0x3B] = bytes([0xFB, 0xED, 0x4D])      # IM 1: ei / reti
        s.pages[ROMPG] = rom
        s.pages[DOTPG] = bytearray(s.file[:0x2000])
        for p in BASIC_SLOTS: s.pages[p] = bytearray(0x2000)
        s.pages[1][RET_AT - 0xE000] = 0x76
        s.pages[1][BASIC_SP - 0xE000:BASIC_SP - 0xE000 + 2] = bytes([RET_AT & 255, RET_AT >> 8])
        line = ('.say ' + cmdline).encode('latin-1')
        s.pages[10][ELINE - 0x4000:ELINE - 0x4000 + len(line) + 1] = line + b'\r'
        s.m = m = z80.Z80Machine()
        s.mmu = [None] * 8
        for k, p in enumerate([ROMPG, DOTPG] + BASIC_SLOTS): s.map(k, p)
        m.pc = 0x2000; m.sp = BASIC_SP; m.iy = 0x5C3A
        m.hl = ELINE + 5
        m.iff1 = True; m.iff2 = True
        s.regs = {0x07: 0, 0x08: 0x10}; s.sel = 0
        for k, p in enumerate([ROMPG, DOTPG] + BASIC_SLOTS): s.regs[0x50 + k] = p
        s.alloc = []; s.allocs = 0; s.frees = 0; s.nextpage = 223; s.badfree = 0
        s.text = ''
        s.dma = []; s.dma_on = False; s.base = 0; s.pos = 0; s.prescale = 0; s.rd = []
        s.heard = []; s.mhz = mhz; s.late = 0
        m.set_output_callback(s.out); m.set_input_callback(s.inp)

    def map(s, slot, page):
        m = s.m
        if s.mmu[slot] is not None:
            s.pages[s.mmu[slot]] = bytearray(m.memory[slot * 0x2000:(slot + 1) * 0x2000])
        if page not in s.pages: s.pages[page] = bytearray(0x2000)
        m.set_memory_block(slot * 0x2000, bytes(s.pages[page]))
        s.mmu[slot] = page

    def skip_ret(s, n):
        sp = s.m.sp; ra = s.m.memory[sp] | (s.m.memory[sp + 1] << 8)
        b = bytes(s.m.memory[ra:ra + n]); ra += n
        s.m.set_memory_block(sp, bytes([ra & 255, ra >> 8]))
        return b

    def carry(s, on):
        s.m.f = (s.m.f | 1) if on else (s.m.f & 0xFE)

    def out(s, port, val):
        m = s.m; lo = port & 0xFF
        if port == 0x243B: s.sel = val; return
        if port == 0x253B:
            s.regs[s.sel] = val
            if 0x50 <= s.sel <= 0x57: s.map(s.sel - 0x50, val)
            return
        if lo == 0x6B: s.dma_byte(val); return
        if lo == 0xE6: s.text += chr(val) if val != 13 else '\n'; return
        if lo == 0xE9: s.skip_ret(2); return
        if lo == 0xE7:
            hook = s.skip_ret(1)[0]
            if hook == 0x8D: m.a = 3; s.carry(False)
            elif hook == 0x9D:
                n = min(m.bc, len(s.file) - s.filepos)
                if n > 0: m.set_memory_block(m.hl, bytes(s.file[s.filepos:s.filepos + n]))
                s.filepos += n; m.bc = n; s.carry(False)
            elif hook == 0x94 and m.de == 0x01BD:
                if m.alt_l == 1:
                    s.alloc.append(s.nextpage); m.e = s.nextpage; s.nextpage -= 1; s.allocs += 1; s.carry(True)
                elif m.alt_l == 3:
                    if m.alt_e in s.alloc: s.alloc.remove(m.alt_e); s.frees += 1; s.carry(True)
                    else: s.badfree += 1; s.carry(False)
            else:
                print('--- esxDOS hook %02X: not in the stand-in' % hook); s.carry(True)

    def inp(s, port):
        if port == 0x253B: return s.regs.get(s.sel, 0)
        if port & 0xFF == 0xFE: return 0xFF
        if port & 0xFF == 0x6B:
            if s.rd: return s.rd.pop(0)
            return 0
        return 0xFF

    def dma_byte(s, v):
        # the program the command sends (sz_dma): what is needed of it
        if v == 0x83: s.dma_on = False; s.dma = []; return
        if v == 0x87:
            s.dma_on = True; s.pos = 0
            d = s.dma
            s.base = d[d.index(0x7D) + 1] | (d[d.index(0x7D) + 2] << 8)
            s.length = d[d.index(0x7D) + 3] | (d[d.index(0x7D) + 4] << 8)
            s.prescale = d[d.index(0x68) + 2]
            return
        if v == 0xA7:            # a read: the port A address
            a = s.base + s.pos
            s.rd = [a & 255, a >> 8]; return
        s.dma.append(v)

    def tper(s):
        mhz = s.mhz or [3.5, 7, 14, 28][s.regs.get(0x07, 0) & 3]
        return mhz * 1e6 * s.prescale / 875000.0

    def run(s, limit_s=30):
        m = s.m; acc = 0.0; t = 0
        while not m.halted:
            if s.dma_on:
                tp = s.tper()
                m.ticks_to_stop = max(1, int(tp + acc)); acc = tp + acc - int(tp + acc)
                m.run()
                s.heard.append(m.memory[s.base + s.pos])
                s.pos = (s.pos + 1) % s.length
            else:
                m.ticks_to_stop = 2000; m.run()
            t += 1
            if len(s.heard) > limit_s * 7812.5: print('--- still going after %d s' % limit_s); break

    def report(s):
        ok = []
        if s.m.pc not in (RET_AT, RET_AT + 1): ok.append('not back in BASIC (pc=%04X)' % s.m.pc)
        if s.mmu[2:8] != BASIC_SLOTS: ok.append('slots 2-7 not BASIC\'s: %s' % s.mmu[2:8])
        if s.m.sp != BASIC_SP + 2: ok.append('SP %04X' % s.m.sp)
        if s.alloc: ok.append('pages still allocated: %s' % s.alloc)
        if s.badfree: ok.append('%d bad frees' % s.badfree)
        if not s.m.iff1: ok.append('interrupts off')
        if s.regs.get(0x07, 0) != 0: ok.append('CPU speed not put back')
        if s.regs.get(0x08) != 0x10: ok.append('NextReg 8 not put back')
        res = 'error' if s.m.f & 1 else '0 OK'
        return '%s, pages %d allocated %d freed%s' % (res, s.allocs, s.frees, (': ' + '; '.join(ok)) if ok else ', clean')

def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    opt = dict(a[2:].split('=', 1) if '=' in a else (a[2:], '1') for a in sys.argv[1:] if a.startswith('--'))
    texts = args or ['Hello, I am your Spectrum Next.', 'Ten ten. Warning, snatcher.', '-h 140 I can say anything you type.']
    T = M.tables(); bad = 0
    for t in texts:
        z = Next(os.path.join(ROOT, 'build', 'SAY'), t, float(opt['mhz']) if 'mhz' in opt else None)
        z.run()
        words = t
        pitch = 108.0
        if t.startswith('-h '):
            pitch = float(t.split()[1]); words = ' '.join(t.split()[2:])
        if words.startswith('-p '):
            cs = [{',': 42, '.': 43, '?': 44}.get(w) if w in ',.?' else M.NRLPH.index(w.upper())
                  for w in words[3:].replace(',', ' , ').replace('.', ' . ').replace('?', ' ? ').split()
                  if w in ',.?' or w.upper() in M.NRLPH]
        else:
            cs = M.codes(words)
        want = bytes((int(x) & 255) ^ 0x80 for x in M.Voice(T, pitch).render(cs))
        heard = bytes(z.heard)
        k = heard.find(want)
        res = 'heard exactly (from sample %d)' % k if k >= 0 else 'NOT AS THE MODEL'
        if k < 0: bad += 1
        print('%r: %s; %d samples heard, the model %d; exit %s' % (t, res, len(heard), len(want), z.report()))
        if z.text: print('--- printed: %r' % z.text)
        if 'wav' in opt:
            w = wave.open(opt['wav'], 'wb'); w.setnchannels(1); w.setsampwidth(1); w.setframerate(7812)
            w.writeframes(heard); w.close()
    sys.exit(1 if bad else 0)

if __name__ == '__main__':
    main()
