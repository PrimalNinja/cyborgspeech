// tools/mkcpr.js - a 6128 Plus cartridge (.cpr) with CPC SPEECH's sounds in it: your system
// cartridge's pages kept as they are, build/SPCART.BIN's pages added from page 8 (CART_FIRST in
// tools/mkspeech.js), any page between left empty. For a cartridge that takes more than 128K
// (a C4CPC, or an emulator).
// (c) 2026 Cyborg Unicorn Pty Ltd
//   node tools/mkcpr.js system.cpr out.cpr [first_page]
//
// A .cpr: RIFF, "AMS!", then a chunk "cbNN" (16K) for each page NN.
'use strict';
var fs = require('fs'), path = require('path');
var a = process.argv.slice(2);
if (a.length < 2) { console.log('node tools/mkcpr.js system.cpr out.cpr [first_page]'); process.exit(1); }
var first = a[2] ? +a[2] : 8;
var src = fs.readFileSync(a[0]);
if (src.toString('latin1', 0, 4) != 'RIFF' || src.toString('latin1', 8, 12) != 'AMS!') throw new Error('mkcpr: ' + a[0] + ' is not a .cpr');
var pages = [];
for (var p = 12; p + 8 <= src.length;) {
	var id = src.toString('latin1', p, p + 4), n = src.readUInt32LE(p + 4);
	if (/^cb\d\d$/.test(id)) pages[+id.slice(2)] = src.subarray(p + 8, p + 8 + n);
	p += 8 + n + (n & 1);
}
var used = pages.reduce(function (k, pg, i) { return pg ? i : k; }, -1);
if (used >= first) throw new Error('mkcpr: the cartridge already uses page ' + used + ': give a first page after it');
var cart = fs.readFileSync(path.join(__dirname, '..', 'build', 'SPCART.BIN'));
for (var k = 0; k * 16384 < cart.length; k++) pages[first + k] = cart.subarray(k * 16384, (k + 1) * 16384);
if (pages.length > 32) throw new Error('mkcpr: more than 32 pages (512K)');
var chunks = [];
for (var i = 0; i < pages.length; i++) {
	var body = Buffer.alloc(16384, 0);
	if (pages[i]) pages[i].copy(body);
	var h = Buffer.alloc(8); h.write('cb' + (i < 10 ? '0' : '') + i, 0, 'latin1'); h.writeUInt32LE(16384, 4);
	chunks.push(h, body);
}
var data = Buffer.concat(chunks);
var head = Buffer.alloc(12); head.write('RIFF', 0, 'latin1'); head.writeUInt32LE(data.length + 4, 4); head.write('AMS!', 8, 'latin1');
fs.writeFileSync(a[1], Buffer.concat([head, data]));
console.log('mkcpr: ' + a[1] + ': ' + pages.length + ' pages (' + pages.length * 16 + 'K), the sounds in ' + first + '-' + (first + k - 1));
