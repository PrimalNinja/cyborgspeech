// tools/mkspeech.js - CPC SPEECH's data: the allophones (assets/voice/<set>/*.wav) made into the
// data ROMs, and the tables and rules the code ROM includes (build/gen/*.inc).
// (c) 2026 Cyborg Unicorn Pty Ltd
//
//   node tools/mkspeech.js [set]          (set: mid, the default; low, high)
//
// Also the Plus's cartridge pages: all three sets (low, mid, high) packed the same way into 16K
// pages from cartridge page CART_FIRST, build/SPCART.BIN (the pages, in order) and
// build/gen/pindex.inc (each sound of each pitch: its page's &DF number, 128 + page, and address).
//
// Each allophone is resampled to 7813 Hz (one sample every two scan lines), and made into the
// player's bytes: the AY's three volumes together, A and C the low 4 bits, B the high 4 (the
// CPC Plus DMA player's encoding, with its noise shaping), ending with 255. A sound never
// crosses a ROM's end. The data ROMs start with an extension ROM's header (type 2, no commands),
// so the firmware leaves them alone.
//
// Writes build/SPDATA1.ROM ... (16K each), build/gen/index.inc (each sound's ROM and address),
// build/gen/tables.inc (the byte -> volume tables), build/gen/rules.inc (the NRL rules, see
// tools/nrl.js), build/gen/speech.json (what went where).
'use strict';
var fs = require('fs'), path = require('path'), cp = require('child_process');
var nrl = require('./nrl.js');
var ROOT = path.join(__dirname, '..');
var SET = process.argv[2] || 'mid';
var RATE = 7813;                         // 15625 / 2 (7812.5), the nearest whole rate
var GEN = path.join(ROOT, 'build', 'gen');
fs.mkdirSync(GEN, { recursive: true });

// the AY's 16 volumes (measured; Caprice32's table), and the three channels' sum for each byte
var AMP = [0, 836, 1212, 1773, 2619, 3875, 5397, 8823, 10392, 16706, 23339, 29292, 36969, 46421, 55195, 65535].map(function (v) { return v / 65535; });
var LV = new Float64Array(256);
for (var i = 0; i < 256; i++) LV[i] = 2 * AMP[i & 15] + AMP[i >> 4];
var ord = []; for (i = 0; i < 255; i++) ord.push(i);          // 255 is the end mark: never a sound
ord.sort(function (p, q) { return LV[p] - LV[q]; });
var SL = ord.map(function (k) { return LV[k]; });
function nearest(v) {
	var lo = 0, hi = SL.length - 1;
	while (hi - lo > 1) { var m = (lo + hi) >> 1; if (SL[m] < v) lo = m; else hi = m; }
	return (v - SL[lo] < SL[hi] - v) ? ord[lo] : ord[hi];
}
var MID = 1.5, HALF = 1.42;
var SILENT = nearest(MID);

// The ROM version's levels: the Z80 writes the three channels one after another (B, A, C, 37 us
// apart), so for a while in every sample some have their new volume and some their old. A byte
// is a step on a ladder from all off to all at 15, each step one channel up by one: between two
// steps every channel only moves the same way, so what is heard on the way is between the two
// (with any of the 255 mixes above, a small change can be a big swap between channels, and the
// in-between is far off - that was the hiss). 46 steps, each the quietest next one.
var LADDER = [[0, 0, 0]];
(function () {
	var v = [0, 0, 0];
	while (v[0] + v[1] + v[2] < 45) {
		var best = null;
		for (var c = 0; c < 3; c++) if (v[c] < 15) {
			var w = v.slice(); w[c]++;
			var L = AMP[w[0]] + AMP[w[1]] + AMP[w[2]];
			if (!best || L < best.L) best = { L: L, w: w };
		}
		v = best.w; LADDER.push(v);
	}
})();
var RL = LADDER.map(function (t) { return AMP[t[0]] + AMP[t[1]] + AMP[t[2]]; });
function rnearest(v) {
	var k = 0;
	for (var j = 1; j < RL.length; j++) if (Math.abs(RL[j] - v) < Math.abs(RL[k] - v)) k = j;
	return k;
}
var RSILENT = rnearest(MID);

// a WAV as floats at RATE (ffmpeg resamples)
function load(file) {
	var raw = cp.execFileSync('ffmpeg', ['-v', 'error', '-i', file, '-ac', '1', '-ar', String(RATE), '-af', 'highpass=f=60', '-f', 'f32le', '-'], { maxBuffer: 1 << 26 });
	return Array.from(new Float32Array(raw.buffer, raw.byteOffset, raw.length >> 2));
}

// the sounds, in code order: the phonemes, then the gaps and the ramps
var CART_FIRST = 8;                      // the first cartridge page (a system cartridge's 128K: 0-7)
var SETS = ['low', 'mid', 'high'];
var peak = 1e-6, loaded = {};
SETS.forEach(function (set) {
	loaded[set] = nrl.PHONEMES.map(function (p) {
		var x = load(path.join(ROOT, 'assets', 'voice', set, p + '.wav'));
		x.forEach(function (v) { peak = Math.max(peak, Math.abs(v)); });
		return { name: p, x: x };
	});
});
var sounds = loaded[SET];
// each sound: 3 ms faded in and out (no clicks at the joins), then the bytes
var FADE = Math.round(RATE * 0.003);
// (no noise shaping: at 7812 Hz it only moves the hiss up to 2-4 kHz, where it is heard most)
function encode(x, pk, rom) {
	pk = pk || peak;
	var out = [];
	for (var i = 0; i < x.length; i++) {
		var f = Math.min(1, i / FADE, (x.length - 1 - i) / FADE);
		var want = MID + x[i] / pk * HALF * f;
		out.push(rom ? rnearest(want) : nearest(want));
	}
	return out;
}
SETS.forEach(function (set) { loaded[set].forEach(function (s) { s.bytes = encode(s.x); }); });
sounds.forEach(function (s) { s.rbytes = encode(s.x, peak, true); });
// the gap between words (25 ms; a comma is 6 of them, a full stop 12), and the ramps from no
// sound to the middle level and back, said at the start and the end of every |SAY
var GAP = Math.round(RATE * 0.025), RAMP = Math.round(RATE * 0.03);
var gap = [], up = [], down = [];
for (i = 0; i < GAP; i++) gap.push(SILENT);
for (i = 0; i < RAMP; i++) { up.push(nearest(MID * i / RAMP)); down.push(nearest(MID * (RAMP - 1 - i) / RAMP)); }
var rgap = [], rup = [], rdown = [];
for (i = 0; i < GAP; i++) rgap.push(RSILENT);
for (i = 0; i < RAMP; i++) { rup.push(rnearest(MID * i / RAMP)); rdown.push(rnearest(MID * (RAMP - 1 - i) / RAMP)); }
SETS.forEach(function (set) {
	loaded[set].push({ name: '_GAP', bytes: gap, rbytes: rgap });
	loaded[set].push({ name: '_UP', bytes: up, rbytes: rup });
	loaded[set].push({ name: '_DOWN', bytes: down, rbytes: rdown });
});

// into ROMs: 8 bytes of header, "SPDATAn" and a 0 (the code ROM checks it is there), then the
// sounds in the ladder's bytes (each ending with 255), none across a ROM's end
var HEADER = [2, 1, 0, 0, 0xC6, 0xC0, 0, 0];   // extension ROM, version 1.0, names at &C006: none
var roms = [], rom = null;
function newRom() { rom = HEADER.concat(Array.from('SPDATA' + (roms.length + 1)).map(function (c) { return c.charCodeAt(0); }), [0]); roms.push(rom); }
newRom();
sounds.forEach(function (s) {
	var n = s.rbytes.length + 1;
	if (n > 16384 - 16) throw new Error('mkspeech: ' + s.name + ' is longer than a ROM');
	if (rom.length + n > 16384) newRom();
	s.rom = roms.length - 1; s.addr = 0xC000 + rom.length;
	s.rbytes.forEach(function (b) { rom.push(b); }); rom.push(255);
});
roms.forEach(function (r, k) {
	var b = Buffer.alloc(16384, 0); Buffer.from(r).copy(b);
	fs.writeFileSync(path.join(ROOT, 'build', 'SPDATA' + (k + 1) + '.ROM'), b);
});

// index.inc: each sound's data ROM (0: the first) and address
var inc = ['; build/gen/index.inc - made by tools/mkspeech.js: each sound\'s data ROM (0 = the one',
	'; after the code ROM) and address. ' + sounds.length + ' sounds, set "' + SET + '"',
	'SOUNDS EQU ' + sounds.length, 'DATAROMS EQU ' + roms.length,
	'PH_GAP EQU ' + nrl.PHONEMES.length, 'PH_UP EQU ' + (nrl.PHONEMES.length + 1), 'PH_DOWN EQU ' + (nrl.PHONEMES.length + 2),
	'snd_index:'];
sounds.forEach(function (s) { inc.push('            db ' + s.rom + ' : dw #' + s.addr.toString(16).toUpperCase() + '    ; ' + s.name); });
fs.writeFileSync(path.join(GEN, 'index.inc'), inc.join('\n') + '\n');

// tables.inc (the ROM version): a byte's (a step on the ladder) volume for channels C, A, B, and
// the one volume of the 4-bit mode. ptables.inc (the Plus): A and C the low 4 bits, B the high 4
var T4 = [], TA = [], TB = [], TC = [], TAC = [], TPB = [];
for (i = 0; i < 256; i++) {
	var t = LADDER[Math.min(i, LADDER.length - 1)];
	TA.push(t[0]); TB.push(t[1]); TC.push(t[2]);
	var best = 0, want4 = RL[Math.min(i, RL.length - 1)] / 3;
	for (var v = 0; v < 16; v++) if (Math.abs(AMP[v] - want4) < Math.abs(AMP[best] - want4)) best = v;
	T4.push(best);
	TAC.push(i & 15); TPB.push(i >> 4);
}
function dbrows(name, t) {
	var r = [name + ':'];
	for (var j = 0; j < t.length; j += 16) r.push('            db ' + t.slice(j, j + 16).join(','));
	return r.join('\n');
}
fs.writeFileSync(path.join(GEN, 'tables.inc'), ['; build/gen/tables.inc - made by tools/mkspeech.js: a ROM sound byte\'s AY volumes',
	'; (tab_c, tab_a, tab_b one after another: copied to P together)',
	dbrows('tab_c', TC), dbrows('tab_a', TA), dbrows('tab_b', TB), dbrows('tab_4', T4)].join('\n') + '\n');
fs.writeFileSync(path.join(GEN, 'ptables.inc'), ['; build/gen/ptables.inc - made by tools/mkspeech.js: a Plus sound byte\'s AY volumes',
	dbrows('tab_ac', TAC), dbrows('tab_b', TPB)].join('\n') + '\n');

// rules.inc: the NRL rules (tools/nrl.js), the 27 groups' addresses then the rules
var R = nrl.compile();
var rr = ['; build/gen/rules.inc - made by tools/mkspeech.js from assets/nrl_rules.json (' + R.rules + ' rules)',
	'PH_WORD EQU ' + nrl.CODE._WORD, 'PH_COMMA EQU ' + nrl.CODE._COMMA, 'PH_STOP EQU ' + nrl.CODE._STOP, 'PH_ASK EQU ' + nrl.CODE._ASK,
	'rules_groups:'];
R.offs.forEach(function (o) { rr.push('            dw rules_body+' + o); });
rr.push('rules_body:');
for (i = 0; i < R.body.length; i += 16) rr.push('            db ' + Array.from(R.body.subarray(i, i + 16)).join(','));
fs.writeFileSync(path.join(GEN, 'rules.inc'), rr.join('\n') + '\n');

// the Plus's cartridge pages: low, mid, high, each sound packed as in the ROMs (no header needed)
var pages = [], page = null, plist = [];
function newPage() { page = [83, 80, 67, 72, CART_FIRST + pages.length, 0, 0, 0]; pages.push(page); }   // "SPCH", the page
newPage();
SETS.forEach(function (set, pi) {
	loaded[set].forEach(function (s) {
		var n = s.bytes.length + 1;
		if (page.length + n > 16384) newPage();
		plist.push({ name: s.name, pitch: set, page: CART_FIRST + pages.length - 1, addr: 0xC000 + page.length });
		s.bytes.forEach(function (b) { page.push(b); }); page.push(255);
	});
});
var cart = Buffer.alloc(16384 * pages.length, 0);
pages.forEach(function (pg, k) { Buffer.from(pg).copy(cart, k * 16384); });
fs.writeFileSync(path.join(ROOT, 'build', 'SPCART.BIN'), cart);
var pinc = ['; build/gen/pindex.inc - made by tools/mkspeech.js: each sound of each pitch (low, mid, high:',
	'; ' + sounds.length + ' each) - its cartridge page\'s &DF number (128 + page) and address',
	'CART_FIRST EQU ' + CART_FIRST, 'CART_PAGES EQU ' + pages.length,
	'PH_GAP EQU ' + nrl.PHONEMES.length, 'PH_UP EQU ' + (nrl.PHONEMES.length + 1), 'PH_DOWN EQU ' + (nrl.PHONEMES.length + 2),
	'psnd_index:'];
plist.forEach(function (s) { pinc.push('            db ' + (128 + s.page) + ' : dw #' + s.addr.toString(16).toUpperCase() + '    ; ' + s.pitch + ' ' + s.name); });
fs.writeFileSync(path.join(GEN, 'pindex.inc'), pinc.join('\n') + '\n');

// the expansion RAM's pages (the moods: assets/voice/<mood>/<pitch>/, made by tools/voice.py
// --moods): plain, happy, sad, angry, each low, mid, high, packed into 16K pages from the 6128's
// second 64K on (page n: &7F00 + &C4 + (n & 3) + 8 x (n >> 2), at &4000). build/SPX/VOICEnn.BIN,
// build/gen/xindex.inc (each sound of each mood and pitch: its page's &7Fxx byte and address)
var MOODS = ['', 'happy', 'sad', 'angry'], xpages = [], xlist = [];
if (MOODS.every(function (m) { return fs.existsSync(path.join(ROOT, 'assets', 'voice', m, 'mid', 'AA.wav')); })) {
	var xs = {}, xpeak = 1e-6;
	MOODS.forEach(function (m) {
		SETS.forEach(function (set) {
			xs[m + '/' + set] = nrl.PHONEMES.map(function (p) {
				var x = m ? load(path.join(ROOT, 'assets', 'voice', m, set, p + '.wav')) : loaded[set][nrl.PHONEMES.indexOf(p)].x;
				x.forEach(function (v) { xpeak = Math.max(xpeak, Math.abs(v)); });
				return { name: p, x: x };
			});
		});
	});
	var xp = null;
	function newX() { xp = [83, 80, 67, 72, xpages.length, 0, 0, 0]; xpages.push(xp); }   // "SPCH", the page
	newX();
	MOODS.forEach(function (m) {
		SETS.forEach(function (set) {
			var list = xs[m + '/' + set].map(function (s) { return { name: s.name, bytes: encode(s.x, xpeak) }; });
			list.push({ name: '_GAP', bytes: gap }, { name: '_UP', bytes: up }, { name: '_DOWN', bytes: down });
			list.forEach(function (s) {
				if (xp.length + s.bytes.length + 1 > 16384) newX();
				var n = xpages.length - 1;
				xlist.push({ name: s.name, mood: m || 'plain', pitch: set, page: n, port: 0xC4 + (n & 3) + 8 * (n >> 2), addr: 0x4000 + xp.length });
				s.bytes.forEach(function (b) { xp.push(b); }); xp.push(255);
			});
		});
	});
	if (xpages.length > 32) throw new Error('mkspeech: the moods need ' + xpages.length + ' pages, more than 512K');
	var XD = path.join(ROOT, 'build', 'SPX');
	fs.mkdirSync(XD, { recursive: true });
	xpages.forEach(function (pg, k) {
		var b = Buffer.alloc(16384, 0); Buffer.from(pg).copy(b);
		fs.writeFileSync(path.join(XD, 'VOICE' + (k < 10 ? '0' : '') + k + '.BIN'), b);
	});
	var xinc = ['; build/gen/xindex.inc - made by tools/mkspeech.js: each sound of each mood (plain, happy, sad,',
		'; angry) and pitch (low, mid, high): ' + sounds.length + ' a set - its page\'s &7Fxx byte and address (at &4000)',
		'XPAGES EQU ' + xpages.length,
		'PH_GAP EQU ' + nrl.PHONEMES.length, 'PH_UP EQU ' + (nrl.PHONEMES.length + 1), 'PH_DOWN EQU ' + (nrl.PHONEMES.length + 2),
		'xsnd_index:'];
	xlist.forEach(function (s) { xinc.push('            db #' + s.port.toString(16).toUpperCase() + ' : dw #' + s.addr.toString(16).toUpperCase() + '    ; ' + s.mood + ' ' + s.pitch + ' ' + s.name); });
	fs.writeFileSync(path.join(GEN, 'xindex.inc'), xinc.join('\n') + '\n');
	console.log('mkspeech: the moods in ' + xpages.length + ' expansion pages (' + (xpages.length * 16) + 'K), build/SPX/VOICE00.BIN on');
}

fs.writeFileSync(path.join(GEN, 'speech.json'), JSON.stringify({
	set: SET, rate: RATE, silent: SILENT, peak: peak, roms: roms.length, ladder: LADDER,
	sounds: sounds.map(function (s) { return { name: s.name, rom: s.rom, addr: s.addr, bytes: s.bytes.length }; }),
	cart_first: CART_FIRST, cart_pages: pages.length,
	plus: plist, moods: xlist
}, null, 1) + '\n');
var total = sounds.reduce(function (a, s) { return a + s.bytes.length; }, 0);
console.log('mkspeech: cartridge pages ' + CART_FIRST + '-' + (CART_FIRST + pages.length - 1) + ' (' + pages.length + ' x 16K, three pitches)');
console.log('mkspeech: ' + sounds.length + ' sounds (' + SET + '), ' + (total / RATE).toFixed(2) + ' s, ' + total + ' bytes in ' + roms.length + ' data ROMs; rules ' + R.body.length + ' bytes');
