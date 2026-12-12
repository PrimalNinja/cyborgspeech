// tools/build.js - CPC SPEECH, all of it, from the recordings in assets/voice:
//   build/SPEECH.ROM, SPDATA1-3.ROM   the ROM version (any CPC with a ROM board) and its sounds
//   build/SPEECHP.BIN, SPCART.BIN     the 6128 Plus version and its cartridge pages
//   build/SPEECHX.BIN, SPX/VOICEnn.BIN the expansion RAM version (6128 Plus + 512K) and its voice
//   build/SPEECH.DSK                  DEMO.BAS (the ROM version's demo)
//   build/SPEECHP.DSK                 SPEECHP.BIN and DEMOP.BAS
//   build/SDX/                        SPEECHX.BAS (the loader), SPEECHX.BIN, DEMOX.BAS and the
//                                     voice (432K: for an SD card, an M4, a hard disc)
//   build/SPEECHX.IMG                 the same on a 64MB hard disc image (FAT32, raw: an X-Mass,
//                                     a CF or SD card, an emulator's IDE file)
//   build/SPEECHX.IDE                 the same, 32MB, FAT16
//   build/SPEECH.CPR                  only when given your system cartridge: tools/mkcpr.js
// (c) 2026 Cyborg Unicorn Pty Ltd
//   node tools/build.js [system.cpr]          (sjasmplus on the PATH, or SJASMPLUS=its path;
//                                              ffmpeg on the PATH)
'use strict';
var fs = require('fs'), path = require('path'), cp = require('child_process');
var ROOT = path.join(__dirname, '..'), B = path.join(ROOT, 'build');
var SJ = process.env.SJASMPLUS || 'sjasmplus';
function run(cmd, args) {
	var r = cp.spawnSync(cmd, args, { stdio: 'inherit' });
	if (r.status !== 0) { console.log('build: ' + cmd + ' failed'); process.exit(1); }
}
function node(tool, args) { run(process.execPath, [path.join(__dirname, tool)].concat(args)); }

node('mkspeech.js', []);
run(SJ, ['--nologo', '--msg=war', '--raw=' + path.join(B, 'SPEECH.ROM'), '--sym=' + path.join(B, 'SPEECH.sym'), path.join(ROOT, 'src', 'speech.asm')]);
run(SJ, ['--nologo', '--msg=war', '--outprefix=' + B + '/', '--sym=' + path.join(B, 'SPEECHP.sym'), path.join(ROOT, 'src', 'speechp.asm')]);
run(SJ, ['--nologo', '--msg=war', '-DXRAM', '--outprefix=' + B + '/', '--sym=' + path.join(B, 'SPEECHX.sym'), path.join(ROOT, 'src', 'speechp.asm')]);

// the discs
var D = path.join(ROOT, 'demo');
node('mkdsk.js', [path.join(B, 'SPEECH.DSK'), 'DEMO.BAS=' + path.join(D, 'DEMO.BAS') + '@ascii']);
node('mkdsk.js', [path.join(B, 'SPEECHP.DSK'), 'DEMOP.BAS=' + path.join(D, 'DEMOP.BAS') + '@ascii',
	'SPEECHP.BIN=' + path.join(B, 'SPEECHP.BIN') + '@7B00,7B00']);

// the expansion RAM version's files: the loader made for the number of voice pages
var J = JSON.parse(fs.readFileSync(path.join(B, 'gen', 'speech.json'), 'utf8'));
var X = path.join(B, 'SDX');
fs.rmSync(X, { recursive: true, force: true });
fs.mkdirSync(X, { recursive: true });
var pages = 1 + J.moods.reduce(function (n, s) { return Math.max(n, s.page); }, 0);
fs.writeFileSync(path.join(X, 'SPEECHX.BAS'), [
	'10 \' CPC SPEECH XRAM: the voice into the expansion RAM, then the commands, then the demo',
	'20 MEMORY &3FFF',
	'30 FOR n=0 TO ' + (pages - 1) + ':PRINT "Loading the voice";n',
	'40 p=&C4+(n AND 3)+8*(n\\4):OUT &7F00,p',
	'50 LOAD "VOICE"+RIGHT$(STR$(100+n),2)+".BIN",&4000',
	'60 OUT &7F00,p:IF PEEK(&4000)<>83 OR PEEK(&4004)<>n THEN OUT &7F00,&C0:PRINT "Page";n;"did not stay in the expansion RAM (&7F00,&";HEX$(p);")":END',
	'70 NEXT',
	'72 FOR n=0 TO ' + (pages - 1) + ':p=&C4+(n AND 3)+8*(n\\4):OUT &7F00,p',
	'74 IF PEEK(&4000)<>83 OR PEEK(&4004)<>n THEN OUT &7F00,&C0:PRINT "Page";n;"was lost: not enough expansion RAM (576K needed)":END',
	'75 NEXT:OUT &7F00,&C0',
	'80 LOAD "SPEECHX.BIN",&4000:CALL &8000',
	'90 RUN "DEMOX.BAS"', ''].join('\r\n'));
fs.copyFileSync(path.join(D, 'DEMOX.BAS'), path.join(X, 'DEMOX.BAS'));
// SPEECHX.BIN with an AMSDOS header (load &4000, run &8000), as mkdsk.js would put it on a disc
function amsdos(name, data, load, exec) {
	var h = Buffer.alloc(128, 0);
	var n = name.split('.');
	h.write((n[0] + '        ').slice(0, 8) + ((n[1] || '') + '   ').slice(0, 3), 1, 'latin1');
	h[18] = 2; h.writeUInt16LE(load, 21); h.writeUInt16LE(data.length, 24); h.writeUInt16LE(exec, 26);
	h.writeUInt16LE(data.length, 64);
	var sum = 0; for (var i = 0; i < 67; i++) sum += h[i]; h.writeUInt16LE(sum, 67);
	return Buffer.concat([h, data]);
}
fs.writeFileSync(path.join(X, 'SPEECHX.BIN'), amsdos('SPEECHX.BIN', fs.readFileSync(path.join(B, 'SPEECHX.BIN')), 0x4000, 0x8000));
for (var k = 0; k < pages; k++) {
	var f = 'VOICE' + (k < 10 ? '0' : '') + k + '.BIN';
	fs.writeFileSync(path.join(X, f), amsdos(f, fs.readFileSync(path.join(B, 'SPX', f)), 0x4000, 0x4000));
}
console.log('build: build/SDX: SPEECHX.BAS, SPEECHX.BIN, DEMOX.BAS and ' + pages + ' voice pages');
var xfiles = ['SPEECHX.BAS', 'SPEECHX.BIN', 'DEMOX.BAS'].concat(
	Array.from({ length: pages }, function (_, k) { return 'VOICE' + (k < 10 ? '0' : '') + k + '.BIN'; })).map(function (f) { return path.join(X, f); });
node('mkide.js', ['--fat32', path.join(B, 'SPEECHX.IMG')].concat(xfiles));
node('mkide.js', [path.join(B, 'SPEECHX.IDE')].concat(xfiles));

if (process.argv[2]) node('mkcpr.js', [process.argv[2], path.join(B, 'SPEECH.CPR')]);
console.log('build: done');
