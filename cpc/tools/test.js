// tools/test.js - CPC SPEECH's three versions run in Caprice32 (tools/cpcrun.py, the libretro
// core) and their sound compared with what tools/speak.js makes on the PC (tools/soundcheck.py):
//   the ROM version on a 6128 (8-bit, then 4-bit and |SAYP), the Plus version on a 6128 Plus
//   (its cartridge pages put in the core's cartridge), the expansion RAM version on a 6128 Plus
//   with 576K (its voice pages put straight into the RAM; the loader is tested on its own: the
//   first 10 pages from a disc, checked byte for byte)
// (c) 2026 Cyborg Unicorn Pty Ltd
//   node tools/test.js            (after tools/build.js; python3 with numpy, the core built)
'use strict';
var fs = require('fs'), path = require('path'), cp = require('child_process');
var ROOT = path.join(__dirname, '..'), B = path.join(ROOT, 'build'), T = path.join(B, 'test');
fs.rmSync(T, { recursive: true, force: true });
fs.mkdirSync(T, { recursive: true });
function py(args) { return cp.execFileSync('python3', args, { encoding: 'utf8', maxBuffer: 1 << 26 }); }
function node(args) { return cp.execFileSync(process.execPath, args, { encoding: 'utf8' }); }
function tool(n) { return path.join(__dirname, n); }
function disc(name, files) { node([tool('mkdsk.js'), path.join(T, name)].concat(files)); return path.join(T, name); }
function bas(name, lines) { var f = path.join(T, name); fs.writeFileSync(f, lines.join('\r\n') + '\r\n'); return name + '=' + f + '@ascii'; }
function cpc(dsk, args) { return py([tool('cpcrun.py'), dsk].concat(args)); }
function alike(wav, ref, from) {
	var out = py([tool('soundcheck.py'), wav, ref, String(from)]);
	return +/overall: ([\d.]+)/.exec(out)[1];
}
// where each thing said starts: the first change after 0.6 s of no change
function starts(wav) {
	var x = fs.readFileSync(wav), out = [], last = -1, prev = null;
	for (var i = 44; i + 4 <= x.length; i += 4) {
		var v = x.readInt16LE(i);
		if (prev !== null && v != prev) { var t = (i - 44) / 4 / 44100; if (last < 0 || t - last > 0.6) out.push(t); last = t; }
		prev = v;
	}
	return out;
}
var fails = 0;
function check(name, v, min) { console.log((v >= min ? 'ok   ' : 'FAIL ') + name + ': ' + v + ' (at least ' + min + ')'); if (v < min) fails++; }
function has(name, text, s) { var ok = text.indexOf(s) >= 0; console.log((ok ? 'ok   ' : 'FAIL ') + name + ': "' + s + '" on the screen'); if (!ok) fails++; }
var ROMS = '--rom=10:' + path.join(B, 'SPEECH.ROM') + ',11:' + path.join(B, 'SPDATA1.ROM') + ',12:' + path.join(B, 'SPDATA2.ROM') + ',13:' + path.join(B, 'SPDATA3.ROM');
var TEXT = 'HELLO, I AM YOUR AMSTRAD.';

// the ROM version: 8-bit
var d = disc('rom1.dsk', [bas('T.BAS', ['10 |SAY,"' + TEXT + '"', '20 PRINT "DONE"'])]);
var s = cpc(d, [ROMS, '--frames=450', '--text', '--wav=' + path.join(T, 'rom1.wav')]);
has('ROM, |SAY', s, 'DONE');
node([tool('speak.js'), TEXT, path.join(T, 'rom1ref.wav')]);
check('ROM, |SAY, 8-bit, like the PC\'s', alike(path.join(T, 'rom1.wav'), path.join(T, 'rom1ref.wav'), starts(path.join(T, 'rom1.wav'))[0] - 0.02), 0.85);
// |SAYP (after |VOICE,0 and back)
d = disc('rom2.dsk', [bas('T.BAS', ['10 |VOICE,1:|SAYP,"HH EH L OW , W ER L D ."', '20 PRINT "DONE"'])]);
s = cpc(d, [ROMS, '--frames=350', '--text', '--wav=' + path.join(T, 'rom2.wav')]);
has('ROM, |SAYP', s, 'DONE');
node([tool('speak.js'), 'HH EH L OW , W ER L D .', path.join(T, 'rom2ref.wav'), '--phonemes']);
check('ROM, |SAYP, like the PC\'s', alike(path.join(T, 'rom2.wav'), path.join(T, 'rom2ref.wav'), starts(path.join(T, 'rom2.wav'))[0] - 0.02), 0.85);
// 4-bit: one channel (the two sides the same)
d = disc('rom3.dsk', [bas('T.BAS', ['10 |VOICE,0:|SAY,"' + TEXT + '"', '20 PRINT "DONE"'])]);
s = cpc(d, [ROMS, '--frames=450', '--text', '--wav=' + path.join(T, 'rom3.wav')]);
has('ROM, 4-bit', s, 'DONE');
var w = fs.readFileSync(path.join(T, 'rom3.wav')), moving = 0, same = true;
for (var i = 44; i + 4 <= w.length; i += 4) { if (w.readInt16LE(i) != w.readInt16LE(i + 2)) same = false; if (i > 44 && w.readInt16LE(i) != w.readInt16LE(i - 4)) moving++; }
console.log((same && moving > 1000 ? 'ok   ' : 'FAIL ') + 'ROM, 4-bit: sound on one channel (' + moving + ' changes)'); if (!(same && moving > 1000)) fails++;

// a data ROM missing (SPDATA2 not in 12): said at start-up
s = cpc(path.join(T, 'rom1.dsk'), ['--rom=10:' + path.join(B, 'SPEECH.ROM') + ',11:' + path.join(B, 'SPDATA1.ROM') + ',13:' + path.join(B, 'SPDATA3.ROM'), '--frames=120', '--text']);
has('ROM, a data ROM missing', s, 'SPDATA2.ROM is not in ROM 012');

// the Plus version: no sounds in the cartridge - no commands, a message
s = cpc(disc('plus0.dsk', [bas('T.BAS', ['10 MEMORY &6FFD:LOAD"SPEECHP.BIN",&7B00:CALL &7B00']), 'SPEECHP.BIN=' + path.join(B, 'SPEECHP.BIN') + '@7B00,7B00']),
	['--model=6128+', '--frames=300', '--text']);
has('Plus, no sounds in the cartridge', s, 'no sounds in the');
// XRAM: no voice in the expansion RAM
s = cpc(disc('xram0.dsk', [bas('T.BAS', ['10 MEMORY &3FFF:LOAD"SPEECHX.BIN",&4000:CALL &8000']), 'SPEECHX.BIN=' + path.join(B, 'SPEECHX.BIN') + '@4000,8000']),
	['--model=6128+', '--frames=600', '--text']);
has('XRAM, no voice in the expansion RAM', s, 'no voice in the');

// the Plus version: in the background
d = disc('plus.dsk', [bas('T.BAS', ['10 MEMORY &6FFD:LOAD"SPEECHP.BIN",&7B00:CALL &7B00', '20 t%=0:|SAY,"' + TEXT + '"',
		'30 |TALKING,@t%:PRINT "TALKING";t%', '40 |TALKING,@t%:IF t% THEN 40', '50 PRINT "DONE"']),
	'SPEECHP.BIN=' + path.join(B, 'SPEECHP.BIN') + '@7B00,7B00']);
s = cpc(d, ['--model=6128+', '--cart=8:' + path.join(B, 'SPCART.BIN'), '--frames=600', '--text', '--wav=' + path.join(T, 'plus.wav')]);
if (process.env.VERBOSE) console.log(s);
has('Plus, back to BASIC at once', s, 'TALKING 1');
has('Plus, |TALKING 0 at the end', s, 'DONE');
node([tool('speak.js'), TEXT, path.join(T, 'plusref.wav'), '--plus']);
check('Plus, like the PC\'s (the tune)', alike(path.join(T, 'plus.wav'), path.join(T, 'plusref.wav'), starts(path.join(T, 'plus.wav'))[0] - 0.02), 0.75);

// the expansion RAM version: three moods
var all = [];
for (var k = 0; fs.existsSync(path.join(B, 'SPX', 'VOICE' + (k < 10 ? '0' : '') + k + '.BIN')); k++) all.push(fs.readFileSync(path.join(B, 'SPX', 'VOICE' + (k < 10 ? '0' : '') + k + '.BIN')));
fs.writeFileSync(path.join(T, 'voice.bin'), Buffer.concat(all));
d = disc('xram.dsk', [bas('T.BAS', ['10 MEMORY &3FFF:LOAD"SPEECHX.BIN",&4000:CALL &8000', '20 t%=0:|MOOD,1:|SAY,"' + TEXT + '":GOSUB 100',
		'30 |MOOD,2:|SAY,"I AM SAD.":GOSUB 100', '40 |MOOD,3:|SAY,"I AM ANGRY!":GOSUB 100', '60 PRINT "DONE":END',
		'100 |TALKING,@t%:IF t% THEN 100', '110 s=TIME:WHILE TIME-s<300:WEND:RETURN']),
	'SPEECHX.BIN=' + path.join(B, 'SPEECHX.BIN') + '@4000,8000']);
s = cpc(d, ['--model=6128+', '--poke=0x10000:' + path.join(T, 'voice.bin'), '--frames=1100', '--text', '--wav=' + path.join(T, 'xram.wav')]);
has('XRAM', s, 'DONE');
// where each one starts: the first sound after a silence
var xs = starts(path.join(T, 'xram.wav'));
[[TEXT, 1], ['I AM SAD.', 2], ['I AM ANGRY!', 3]].forEach(function (u, n) {
	var ref = path.join(T, 'xref' + n + '.wav');
	node([tool('speak.js'), u[0], ref, '--mood=' + u[1]]);
	// the best of a few places near the start found (the last pause of the one before is silent)
	var best = alike(path.join(T, 'xram.wav'), ref, Math.max(0, xs[n] - 0.02));
	check('XRAM, mood ' + u[1] + ', like the PC\'s', best, 0.6);
});
// the loader: the first 10 voice pages from a disc into the expansion RAM, byte for byte
var files = [];
for (k = 0; k < 10; k++) { var f = 'VOICE0' + k + '.BIN'; files.push(f + '=' + path.join(B, 'SDX', f)); }
d = disc('loader.dsk', [bas('T.BAS', ['10 MEMORY &3FFF', '20 FOR n=0 TO 9', '30 OUT &7F00,&C4+(n AND 3)+8*(n\\4)',
	'40 LOAD "VOICE"+RIGHT$(STR$(100+n),2)+".BIN",&4000', '50 NEXT', '60 OUT &7F00,&C0:PRINT "LOADED"'])].concat(files));
s = cpc(d, ['--model=6128+', '--frames=3000', '--text', '--dump=3000', '--out=' + path.join(T, 'loader')]);
has('XRAM loader', s, 'LOADED');
var ram = fs.readFileSync(path.join(T, 'loader_03000.ram')), good = 0;
for (k = 0; k < 10; k++) if (ram.subarray(0x10000 + k * 16384, 0x10000 + (k + 1) * 16384).equals(all[k])) good++;
check('XRAM loader, pages in the right banks', good, 10);

console.log(fails ? fails + ' FAILED' : 'all passed');
process.exit(fails ? 1 : 0);
