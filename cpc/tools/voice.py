# tools/voice.py - the allophones' source recordings, made with eSpeak NG (one voice, flat pitch)
# (c) 2026 Cyborg Unicorn Pty Ltd
#
# Writes assets/voice/<set>/<PH>.wav (22050 Hz, 16 bit, mono) for every phoneme the NRL rules
# produce (ARPAbet names: AA AE ... ZH), in three pitches: low, mid, high. Each one is cut out of
# a short phrase eSpeak says, at the phoneme boundaries eSpeak reports.
#
# These are a robotic stand-in: replace any WAV with your own recording of the same sound (any
# rate, mono) and rebuild - tools/mkspeech.js takes whatever is there.
#
# The moods, for the expansion RAM version (assets/voice/<mood>/<pitch>/): the same voice made
# happy (higher, quicker), sad (lower, slower, quieter) and angry (rough, quick, loud) - a
# stand-in for recordings said that way.
#
#   pip install espeakng-loader      (eSpeak NG's library and data, no install of eSpeak needed)
#   python3 tools/voice.py           (the plain voice: assets/voice/<pitch>/)
#   python3 tools/voice.py --moods   (and the moods)
import os, sys, wave, struct, ctypes as C
import espeakng_loader as L

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')

# ARPAbet -> eSpeak's phoneme mnemonic, and how it is said (the phrase it is cut from)
#   V: a vowel, said alone ([['x]])        C: a consonant, said between schwas ([[@x'A:]])
PHONEMES = [
    ('AA', 'A:', 'V'), ('AE', 'a', 'V'), ('AH', 'V', 'V'), ('AO', 'O:', 'V'), ('AW', 'aU', 'V'),
    ('AX', '@', 'V'), ('AY', 'aI', 'V'), ('EH', 'E', 'V'), ('ER', '3:', 'V'), ('EY', 'eI', 'V'),
    ('IH', 'I', 'V'), ('IY', 'i:', 'V'), ('OW', 'oU', 'V'), ('OY', 'OI', 'V'), ('UH', 'U', 'V'),
    ('UW', 'u:', 'V'),
    ('B', 'b', 'C'), ('CH', 'tS', 'C'), ('D', 'd', 'C'), ('DH', 'D', 'C'), ('F', 'f', 'C'),
    ('G', 'g', 'C'), ('HH', 'h', 'C'), ('JH', 'dZ', 'C'), ('K', 'k', 'C'), ('L', 'l', 'C'),
    ('M', 'm', 'C'), ('N', 'n', 'C'), ('NX', 'N', 'C'), ('P', 'p', 'C'), ('R', 'r', 'C'),
    ('S', 's', 'C'), ('SH', 'S', 'C'), ('T', 't', 'C'), ('TH', 'T', 'C'), ('V', 'v', 'C'),
    ('W', 'w', 'C'), ('WH', 'w', 'C'), ('Y', 'j', 'C'), ('Z', 'z', 'C'), ('ZH', 'Z', 'C'),
]
PITCHES = [('low', 30), ('mid', 50), ('high', 72)]
# the longest each cut is kept (ms): short vowels short, diphthongs whole, stops just the burst
MAXMS = {'AA': 160, 'AE': 140, 'AH': 110, 'AO': 160, 'AW': 230, 'AX': 70, 'AY': 230, 'EH': 110,
         'ER': 150, 'EY': 200, 'IH': 100, 'IY': 150, 'OW': 210, 'OY': 230, 'UH': 100, 'UW': 150,
         'B': 60, 'CH': 90, 'D': 60, 'DH': 70, 'F': 100, 'G': 70, 'HH': 70, 'JH': 90, 'K': 70,
         'L': 80, 'M': 90, 'N': 90, 'NX': 90, 'P': 60, 'R': 80, 'S': 110, 'SH': 110, 'T': 60,
         'TH': 90, 'V': 80, 'W': 80, 'WH': 80, 'Y': 70, 'Z': 100, 'ZH': 100}

lib = C.CDLL(L.get_library_path())
class EV(C.Structure):
    _fields_ = [('type', C.c_int), ('uid', C.c_uint), ('text_position', C.c_int), ('length', C.c_int),
                ('audio_position', C.c_int), ('sample', C.c_int), ('user_data', C.c_void_p), ('id', C.c_char * 8)]
CB = C.CFUNCTYPE(C.c_int, C.POINTER(C.c_short), C.c_int, C.POINTER(EV))
pcm = []; events = []
def callback(wav, n, ev):
    for i in range(n): pcm.append(wav[i])
    i = 0
    while ev[i].type != 0:
        if ev[i].type == 7: events.append((ev[i].sample, ev[i].id.decode('latin1')))
        i += 1
    return 0
_cb = CB(callback)
RATE = lib.espeak_Initialize(2, 0, L.get_data_path().encode(), 1)
lib.espeak_SetSynthCallback(_cb)
lib.espeak_SetVoiceByName(b'en-us')
lib.espeak_SetParameter(1, 140, 0)       # rate: a little slow, for clear sounds
lib.espeak_SetParameter(4, 0, 0)         # pitch range 0: flat

def say(text):
    del pcm[:]; del events[:]
    t = text.encode('latin1')
    lib.espeak_Synth(t, len(t) + 1, 0, 0, 0, 0x100, None, None)
    lib.espeak_Synchronize()
    return list(pcm), list(events)

def cut(arpa, m, kind):
    if kind == 'V':
        samples, ev = say("[['" + m + "]]")
    else:
        samples, ev = say("[[@" + m + "'A:]]")
    # the phoneme's event (its mnemonic, stress marks aside), to the next event
    for i, (pos, name) in enumerate(ev):
        if name.replace("'", '').replace(',', '') == m:
            end = ev[i + 1][0] if i + 1 < len(ev) else len(samples)
            seg = samples[pos:end]
            n = RATE * MAXMS[arpa] // 1000
            if kind == 'C' and len(seg) > n:
                seg = seg[len(seg) - n:]        # a consonant: its end (the burst, the release)
            return seg[:n]
    raise SystemExit('voice.py: no %s (%s) in %r' % (arpa, m, ev))

def write(path, seg):
    with wave.open(path, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(struct.pack('<%dh' % len(seg), *seg))

# mood: (folder, voice, rate, pitch added, amplitude, how long the cuts are kept)
MOODS = [('', 'en-us', 140, 0, 100, 1.0)]
if '--moods' in sys.argv:
    MOODS += [('happy', 'en-us', 170, 18, 110, 0.85), ('sad', 'en-us', 105, -14, 75, 1.3),
              ('angry', 'en-us+croak', 165, 6, 140, 0.9)]
BASE = dict(MAXMS)
for mood, voice, rate, up, amp, longer in MOODS:
    lib.espeak_SetVoiceByName(voice.encode())
    lib.espeak_SetParameter(1, rate, 0)
    lib.espeak_SetParameter(2, amp, 0)
    lib.espeak_SetParameter(4, 0, 0)
    for k in BASE: MAXMS[k] = int(BASE[k] * longer)
    for setname, pitch in PITCHES:
        lib.espeak_SetParameter(3, max(0, min(99, pitch + up)), 0)
        d = os.path.join(ROOT, 'assets', 'voice', mood, setname) if mood else os.path.join(ROOT, 'assets', 'voice', setname)
        os.makedirs(d, exist_ok=True)
        total = 0
        for arpa, m, kind in PHONEMES:
            seg = cut(arpa, m, kind)
            write(os.path.join(d, arpa + '.wav'), seg)
            total += len(seg)
        print('%s %s (pitch %d): %d phonemes, %.1f s' % (mood or 'plain', setname, pitch + up, len(PHONEMES), total / RATE))
