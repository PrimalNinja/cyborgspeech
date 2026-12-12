# build3.py - CPC SPEECH v3: everything built from the source, then checked.
# (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
#
#   python3 tools/build3.py [--check]      (sjasmplus on the PATH, or SJASMPLUS=its path; node)
#
# Makes (build/):
#   gen/v3data.bin, gen/v3tab.inc    the voice's tables (tools/v3model.py)
#   gen/rules.inc                    the NRL rules (tools/mkrules.js)
#   gen/v3cpc.bin (.sym)             the CPC's RAM part (copied to &8700 for each command)
#   SPEECH3.ROM (.sym, .lst), SAYDATA.ROM     the CPC's ROMs
#   test/SPEECH3_C4ONLY.ROM          a test build that uses bank &C4 only (parts of 1.6 s)
#   test/SPEECH3_DIAG.ROM            a diagnostic build: the border colour shows each stage
#   ../zxn/build/SAY (.sym, .lst)    the Next's dot command (its 8K, then v3data.bin)
#   SPEECH3.DSK                      DEMO3.BAS
#   v3test.bin (.sym)                the Z80 voice on its own (tools/v3check.py)
# --check then runs tools/v3check.py, ../zxn/tools/sayrun.py and tools/cpc3run.py.
import os, sys, subprocess, shutil
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..'))
ZXN = os.path.abspath(os.path.join(ROOT, '..', 'zxn')); ZB = os.path.join(ZXN, 'build')    # <--- NEW: the Next's part
B = os.path.join(ROOT, 'build'); GEN = os.path.join(B, 'gen'); SRC = os.path.join(ROOT, 'src')
SJ = os.environ.get('SJASMPLUS') or shutil.which('sjasmplus') or '/home/claude/bin/sjasmplus'

def run(args, cwd=None):
    r = subprocess.run(args, cwd=cwd, capture_output=True, text=True)
    out = (r.stdout + r.stderr).strip()
    if out: print(out)
    if r.returncode: raise SystemExit('build3: failed: ' + ' '.join(args))

def asm(src, cwd, extra=()):
    run([SJ, '--nologo', '--msg=war'] + list(extra) + [src], cwd=cwd)

os.makedirs(GEN, exist_ok=True)
run(['python3', os.path.join(HERE, 'v3model.py'), '--tables', GEN])
run(['node', os.path.join(HERE, 'mkrules.js')])
# the CPC's RAM part (at &8700)
asm('v3cpc.asm', SRC, ['--sym=' + os.path.join(GEN, 'v3cpc.sym')])
print('build3: the RAM part %d bytes' % os.path.getsize(os.path.join(GEN, 'v3cpc.bin')))
asm('speech3.asm', SRC, ['--sym=' + os.path.join(B, 'SPEECH3.sym'), '--lst=' + os.path.join(B, 'SPEECH3.lst')])
# the test build: bank &C4 only (to tell whether something else on a machine is in &C5-&C7)
os.makedirs(os.path.join(B, 'test'), exist_ok=True)
asm('v3cpc.asm', SRC, ['-DC4ONLY', '--sym=' + os.path.join(GEN, 'v3cpc_c4.sym')])
asm('speech3.asm', SRC, ['-DC4ONLY', '--sym=' + os.path.join(B, 'test', 'SPEECH3_C4ONLY.sym')])
# the diagnostic build: the border shows each stage (red started, yellow memory kept, green the codes
# made, blue making the voice, cyan playing, magenta memory back, white returning)
asm('v3cpc.asm', SRC, ['-DDIAG', '--sym=' + os.path.join(GEN, 'v3cpc_diag.sym')])
asm('speech3.asm', SRC, ['-DDIAG', '--sym=' + os.path.join(B, 'test', 'SPEECH3_DIAG.sym')])
shutil.copyfile(os.path.join(GEN, 'v3data.bin'), os.path.join(B, 'SAYDATA.ROM'))
os.makedirs(ZB, exist_ok=True)    # <--- NEW
asm('sayzxn.asm', os.path.join(ZXN, 'src'), ['--sym=' + os.path.join(ZB, 'SAY.sym'), '--lst=' + os.path.join(ZB, 'SAY.lst')])    # <--- CHANGED
asm('v3test.asm', os.path.join(ROOT, 'test'), ['--sym=' + os.path.join(B, 'v3test.sym')])
run(['node', os.path.join(HERE, 'mkdsk.js'), os.path.join(B, 'SPEECH3.DSK'),
     'DEMO3.BAS=' + os.path.join(ROOT, 'demo', 'DEMO3.BAS') + '@ascii'])
for f in ('SPEECH3.ROM', 'SAYDATA.ROM', 'SPEECH3.DSK'):    # <--- CHANGED
    print('build3: build/%s %d bytes' % (f, os.path.getsize(os.path.join(B, f))))
print('build3: zxn/build/SAY %d bytes' % os.path.getsize(os.path.join(ZB, 'SAY')))    # <--- NEW
if '--check' in sys.argv:
    run(['python3', os.path.join(HERE, 'v3check.py')])
    run(['python3', os.path.join(ZXN, 'tools', 'sayrun.py')])    # <--- CHANGED
    run(['python3', os.path.join(HERE, 'cpc3run.py')])
print('build3: done')
