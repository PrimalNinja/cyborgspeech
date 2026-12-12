// tools/speak.js - what |SAY says, made on the PC: the same rules, the same sounds from the data
// ROMs, as a WAV (the AY's three channels' sum, at 7812.5 Hz) - to hear the voice before it goes
// to a CPC, and to check the CPC's sound against.
// (c) 2026 Cyborg Unicorn Pty Ltd
//   node tools/speak.js "text" out.wav [--phonemes] [--plus[=pitch]]     (after tools/mkspeech.js)
//   --plus: as the Plus says it, from the cartridge pages (build/SPCART.BIN), each word in its
//     pitch: 0 low, 1 middle, 2 high, 3 (the default) the tune (as speechp.asm's intone)
//   --mood=n: as the expansion RAM version says it in mood n (0 plain, 1 happy, 2 sad, 3 angry),
//     from build/SPX/VOICEnn.BIN (with --plus=pitch for the pitch, the tune by default)
'use strict';
var fs = require('fs'), path = require('path');
var nrl = require('./nrl.js');
var ROOT = path.join(__dirname, '..');

function sounds(text, phonemes) {
	var J = JSON.parse(fs.readFileSync(path.join(ROOT, 'build', 'gen', 'speech.json'), 'utf8'));
	var GAP = nrl.PHONEMES.length, UP = GAP + 1, DOWN = GAP + 2;
	var codes;
	if (phonemes) {
		codes = [];
		text.toUpperCase().split(/\s+/).forEach(function (w) {
			if (w == ',') codes.push(nrl.CODE._COMMA);
			else if (w == '.') codes.push(nrl.CODE._STOP);
			else if (w == '?') codes.push(nrl.CODE._ASK);
			else if (nrl.CODE[w] !== undefined && w[0] != '_') codes.push(nrl.CODE[w]);
		});
	} else codes = nrl.translate(nrl.compile(), text);
	// as the Z80 does: the ramp up, the phonemes and the pauses' gaps (at most 250), the ramp down
	var list = [UP];
	function add(s) { if (list.length < 250) list.push(s); }
	codes.forEach(function (c) {
		if (c < GAP) add(c);
		else for (var k = c == nrl.CODE._WORD ? 1 : c == nrl.CODE._COMMA ? 6 : 12; k > 0; k--) add(GAP);
	});
	add(DOWN);
	return { J: J, list: list };
}

function codesOf(text, phonemes) {
	if (!phonemes) return nrl.translate(nrl.compile(), text);
	var codes = [];
	text.toUpperCase().split(/\s+/).forEach(function (w) {
		if (w == ',') codes.push(nrl.CODE._COMMA);
		else if (w == '.') codes.push(nrl.CODE._STOP);
		else if (w == '?') codes.push(nrl.CODE._ASK);
		else if (nrl.CODE[w] !== undefined && w[0] != '_') codes.push(nrl.CODE[w]);
	});
	return codes;
}
// the Plus: the codes (at most 250) to sounds with pitches, as speechp.asm's intone
function intone(codes, mode) {
	var N = nrl.PHONEMES.length + 3, GAP = nrl.PHONEMES.length, W = nrl.CODE._WORD;
	codes = codes.slice(0, 250); codes.push(255);
	var out = [GAP + 1 + N];
	function emit(c) { if (out.length < 250) out.push(c); }
	var i = 0;
	while (codes[i] != 255) {
		var c = codes[i];
		if (c >= W) { i++; for (var k = c == W ? 1 : c == nrl.CODE._COMMA ? 6 : 12; k > 0; k--) emit(GAP + N); continue; }
		var p = mode;
		if (p > 2) {
			var j = i; while (codes[j] < W) j++;
			p = null;
			for (; p === null; j++) {
				var d = codes[j];
				if (d == 255 || d == nrl.CODE._STOP) p = 0;
				else if (d == nrl.CODE._COMMA || d == nrl.CODE._ASK) p = 2;
				else if (d < W) p = 1;
			}
		}
		while (codes[i] < W) emit(codes[i++] + N * p);
	}
	emit(GAP + 2 + N);
	return out;
}
function renderPlus(text, phonemes, mode) {
	var J = JSON.parse(fs.readFileSync(path.join(ROOT, 'build', 'gen', 'speech.json'), 'utf8'));
	var cart = fs.readFileSync(path.join(ROOT, 'build', 'SPCART.BIN'));
	var list = intone(codesOf(text, phonemes), mode), bytes = [];
	list.forEach(function (c) {
		var s = J.plus[c], a = (s.page - J.cart_first) * 16384 + s.addr - 0xC000;
		while (cart[a] != 255) bytes.push(cart[a++]);
	});
	return { bytes: bytes, list: list };
}

function renderX(text, phonemes, mode, mood) {
	var J = JSON.parse(fs.readFileSync(path.join(ROOT, 'build', 'gen', 'speech.json'), 'utf8'));
	var pages = {};
	var list = intone(codesOf(text, phonemes), mode), bytes = [], per = (nrl.PHONEMES.length + 3) * 3;
	list.forEach(function (c) {
		var s = J.moods[mood * per + c];
		var pg = pages[s.page] || (pages[s.page] = fs.readFileSync(path.join(ROOT, 'build', 'SPX', 'VOICE' + (s.page < 10 ? '0' : '') + s.page + '.BIN')));
		var a = s.addr - 0x4000;
		while (pg[a] != 255) bytes.push(pg[a++]);
	});
	return { bytes: bytes, list: list };
}

function render(text, phonemes) {
	var s = sounds(text, phonemes), J = s.J, roms = [];
	for (var k = 0; k < J.roms; k++) roms.push(fs.readFileSync(path.join(ROOT, 'build', 'SPDATA' + (k + 1) + '.ROM')));
	var bytes = [];
	s.list.forEach(function (c) {
		var snd = J.sounds[c], r = roms[snd.rom], a = snd.addr - 0xC000;
		while (r[a] != 255) bytes.push(r[a++]);
	});
	return { bytes: bytes, list: s.list, rom: true };
}

var AMP = [0, 836, 1212, 1773, 2619, 3875, 5397, 8823, 10392, 16706, 23339, 29292, 36969, 46421, 55195, 65535].map(function (v) { return v / 65535; });
// a byte's level (0-3): the Plus's (A and C the low 4 bits, B the high 4), or the ROM's (a step
// on the ladder: speech.json's ladder, each step's A, B, C volumes)
function levels(rom) {
	var L = [];
	if (rom) {
		var J = JSON.parse(fs.readFileSync(path.join(ROOT, 'build', 'gen', 'speech.json'), 'utf8'));
		for (var i = 0; i < 256; i++) { var t = J.ladder[Math.min(i, J.ladder.length - 1)]; L.push(AMP[t[0]] + AMP[t[1]] + AMP[t[2]]); }
	} else for (i = 0; i < 256; i++) L.push(2 * AMP[i & 15] + AMP[i >> 4]);
	return L;
}
function wav(bytes, file, rom) {
	var LV = levels(rom);
	var n = bytes.length, rate = 7813, b = Buffer.alloc(44 + n * 2);
	b.write('RIFF', 0); b.writeUInt32LE(36 + n * 2, 4); b.write('WAVEfmt ', 8); b.writeUInt32LE(16, 16);
	b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22); b.writeUInt32LE(rate, 24); b.writeUInt32LE(rate * 2, 28);
	b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34); b.write('data', 36); b.writeUInt32LE(n * 2, 40);
	bytes.forEach(function (v, i) { b.writeInt16LE(Math.round((LV[v] - 1.5) / 1.5 * 32000), 44 + i * 2); });
	fs.writeFileSync(file, b);
}

module.exports = { sounds: sounds, render: render, renderPlus: renderPlus, renderX: renderX, intone: intone, wav: wav };

if (require.main === module) {
	var a = process.argv.slice(2), ph = a.indexOf('--phonemes') >= 0, plus = null, mood = null;
	a = a.filter(function (x) {
		if (x.indexOf('--plus') == 0) { plus = x.indexOf('=') > 0 ? +x.split('=')[1] : 3; return false; }
		if (x.indexOf('--mood=') == 0) { mood = +x.split('=')[1]; return false; }
		return x != '--phonemes';
	});
	var r = mood !== null ? renderX(a[0], ph, plus === null ? 3 : plus, mood) : plus !== null ? renderPlus(a[0], ph, plus) : render(a[0], ph);
	wav(r.bytes, a[1] || 'say.wav', r.rom);
	console.log((r.bytes.length / 7812.5).toFixed(2) + ' s, ' + r.list.length + ' sounds');
}
