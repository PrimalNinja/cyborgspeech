# tools/clarity.py - how clear speech is, scored by a speech recogniser (PocketSphinx, its own US
# English model): each sound file is recognised and compared word for word with the text that
# was said. The score is the share of words recognised (1 = all). A recogniser is a harsh
# listener (it was made for human voices), so use the scores to compare voices with each other.
# (c) 2026 Cyborg Unicorn Pty Ltd
#   pip install pocketsphinx                (its model comes with it)
#   python3 tools/clarity.py list.txt --phones    the sounds heard, against the words' sounds
#   python3 tools/clarity.py list.txt [common.txt]
#     list.txt: lines of  file.wav|the words said
#     common.txt: a word list (most common first). With it the recogniser hears only a closed
#       vocabulary - the words said plus the 300 most common as decoys, in any order - so the
#       score is whether the words can be told apart, not whether a recogniser made for human
#       voices is fooled
import os, pocketsphinx
import sys, subprocess, re
from pocketsphinx import Decoder

def words(s):
    return re.sub(r"[^a-z' ]", ' ', s.lower()).split()

def recognise(dec, path):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-ac', '1', '-ar', '16000', '-f', 's16le', '-'],
                         capture_output=True, check=True).stdout
    dec.start_utt(); dec.process_raw(raw, full_utt=True); dec.end_utt()
    h = dec.hyp()
    return h.hypstr if h else ''

def matched(ref, hyp):
    # the longest common sequence of words: how many of the words said were heard, in order
    a, b = words(ref), words(hyp)
    t = [[0] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i in range(len(a)):
        for j in range(len(b)):
            t[i + 1][j + 1] = t[i][j] + 1 if a[i] == b[j] else max(t[i][j + 1], t[i + 1][j])
    return t[-1][-1], len(a)

def closed(lines, common):
    model = os.path.join(os.path.dirname(pocketsphinx.__file__), 'model', 'en-us')
    pron = {}
    for l in open(os.path.join(model, 'cmudict-en-us.dict')):
        w, p = l.split(' ', 1)
        if '(' not in w: pron[w] = p.strip()
    vocab = set()
    for l in lines: vocab.update(words(l.split('|', 1)[1]))
    vocab.update([w.strip() for w in open(common)][:300])
    vocab = sorted(w for w in vocab if w in pron)
    d = '/tmp/clarity_dict.txt'
    open(d, 'w').write(''.join('%s %s\n' % (w, pron[w]) for w in vocab))
    # a flat language model: every word as likely as any other, one after another
    lm = '/tmp/clarity.lm'
    pr = '%.4f' % -__import__('math').log10(len(vocab) + 1)
    open(lm, 'w').write('\\data\\\nngram 1=%d\n\n\\1-grams:\n' % (len(vocab) + 2) +
        '-99 <s>\n%s </s>\n' % pr + ''.join('%s %s\n' % (pr, w) for w in vocab) + '\n\\end\\\n')
    return Decoder(samprate=16000, logfn='/dev/null', dict=d, lm=lm)

# phones: the recogniser's phone decoder (no words, no grammar): the sounds it hears, against the
# sounds of the words (its dictionary), as the share heard in order (longest common sequence)
def phones_mode(lines):
    model = os.path.join(os.path.dirname(pocketsphinx.__file__), 'model', 'en-us')
    pron = {}
    for l in open(os.path.join(model, 'cmudict-en-us.dict')):
        w, p = l.split(' ', 1)
        if '(' not in w: pron[w] = p.split()
    dec = Decoder(samprate=16000, logfn='/dev/null', allphone=os.path.join(model, 'en-us-phone.lm.bin'), lw=2.0, beam=1e-20, pbeam=1e-20)
    got = tot = 0
    for line in lines:
        path, ref = line.rstrip('\n').split('|', 1)
        rp = [ph for w in words(ref) for ph in pron.get(w, [])]
        raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-ac', '1', '-ar', '16000', '-f', 's16le', '-'],
                             capture_output=True, check=True).stdout
        dec.start_utt(); dec.process_raw(raw, full_utt=True); dec.end_utt()
        hp = [s.word for s in dec.seg() if s.word not in ('SIL', '+SPN+', '+NSN+', '<s>', '</s>')]
        m, n = matched(' '.join(rp), ' '.join(hp))
        got += m; tot += n
    print('phones: %.3f (%d of %d)' % (got / max(1, tot), got, tot))

if __name__ == '__main__' and '--phones' in sys.argv:
    phones_mode([l for l in open(sys.argv[1]) if '|' in l])
    sys.exit(0)

if __name__ == '__main__':
    lines = [l for l in open(sys.argv[1]) if '|' in l]
    dec = closed(lines, sys.argv[2]) if len(sys.argv) > 2 else Decoder(samprate=16000, logfn='/dev/null')
    got = tot = 0
    for line in lines:
        path, ref = line.rstrip('\n').split('|', 1)
        hyp = recognise(dec, path)
        m, n = matched(ref, hyp)
        got += m; tot += n
        print('%4.2f  %-40s -> %s' % (m / max(1, n), ref[:40], hyp))
    print('clarity: %.2f (%d of %d words)' % (got / max(1, tot), got, tot))
