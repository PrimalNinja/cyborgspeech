# compare3.py - v3 against the others: test/sentences.txt said by each, scored by tools/clarity.py
# (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
#
#   python3 tools/compare3.py [out folder] [--cascade=path/to/IRON NINE tools/voice.py]
#
# The voices:
#   v3-ideal   v3's samples, no echo, as numbers (no output stage)
#   v3-dac     v3 as the Next plays it (8 bits, the echo)
#   v3-ay3     v3 as a CPC plays it on three AY channels (the ladder)
#   v3-ay1     v3 on one AY channel
#   v2         tools/synth2.js --ideal (the formant synth of round 2)
#   cascade    the voice v3 is made to sound like: IRON NINE's tools/voice.py (a cascade
#              formant synth at 21875 a second), given the same phonemes (if --cascade is given)
# Each folder gets the sounds and a list for clarity.py; the scores are printed.
import os, sys, subprocess, importlib.util
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
sys.path.insert(0, HERE)
import synth3

args = [a for a in sys.argv[1:] if not a.startswith('--')]
opt = dict(a[2:].split('=', 1) for a in sys.argv[1:] if a.startswith('--') and '=' in a)
OUT = args[0] if args else '/tmp/compare3'
lines = [l.strip() for l in open(os.path.join(ROOT, 'test', 'sentences.txt')) if l.strip()]

cascade = None
if 'cascade' in opt:
    spec = importlib.util.spec_from_file_location('cvoice', opt['cascade'])
    cascade = importlib.util.module_from_spec(spec); spec.loader.exec_module(cascade)

def cascade_say(text):
    # IRON NINE's voice, its word list filled from v3's front end for these words
    import re
    for w in re.findall(r"[A-Za-z']+", text):
        phs = [p for p in synth3.to_phonemes(w) if p[0] not in '|,.?']
        cascade.WORDS[w.upper()] = ' '.join(p + ('1' if s in (1, 2) and cascade.P[p][0] in 'VD' else '') for p, s in phs)
    return cascade.finish(cascade.synth(re.sub(r"[^A-Za-z' ,]", ' ', text).upper()))

voices = ['v3-ideal', 'v3-dac', 'v3-ay3', 'v3-ay1', 'v2'] + (['cascade'] if cascade else [])
for v in voices:
    d = os.path.join(OUT, v); os.makedirs(d, exist_ok=True)
    lst = []
    for i, t in enumerate(lines):
        p = os.path.join(d, '%02d.wav' % i)
        if v == 'v3-ideal': synth3.save(p, synth3.say(t, 'ideal', echo=False))
        elif v == 'v3-dac': synth3.save(p, synth3.say(t, 'dac'))
        elif v == 'v3-ay3': synth3.save(p, synth3.say(t, 'ay3'))
        elif v == 'v3-ay1': synth3.save(p, synth3.say(t, 'ay1'))
        elif v == 'v2': subprocess.run(['node', os.path.join(HERE, 'synth2.js'), t, p, '--ideal'], check=True, capture_output=True)
        elif v == 'cascade': synth3.save(p, cascade_say(t), cascade.OUTSR)
        lst.append('%s|%s' % (p, t))
    open(os.path.join(d, 'list.txt'), 'w').write('\n'.join(lst) + '\n')
    r = subprocess.run(['python3', os.path.join(HERE, 'clarity.py'), os.path.join(d, 'list.txt'), '--phones'], capture_output=True, text=True)
    print('%-9s %s' % (v, r.stdout.strip().split('\n')[-1]))
