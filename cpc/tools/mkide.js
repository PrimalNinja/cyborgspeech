// tools/mkide.js - a hard disc image (raw: a partition table, then one FAT partition) with files
// in its top folder, for an IDE interface (an X-Mass, a Symbiface II) or a CF / SD card, read by
// UniDOS or SymbOS. The files go in as they are (keep their AMSDOS headers).
//   FAT16: 32MB, 2K clusters (the default)
//   FAT32: 64MB, 512-byte clusters (--fat32)
// (c) 2026 Cyborg Unicorn Pty Ltd
//   node tools/mkide.js [--fat32] out.img file ...         (each file under its own name, 8.3)
'use strict';
var fs = require('fs'), path = require('path');
var a = process.argv.slice(2), F32 = a[0] == '--fat32';
if (F32) a.shift();
if (a.length < 2) { console.log('node tools/mkide.js [--fat32] out.img file ...'); process.exit(1); }
var SS = 512, TOTAL = F32 ? 131072 : 65536, START = 2048, PSEC = TOTAL - START;
var SPC = F32 ? 1 : 4, RES = F32 ? 32 : 1, NFAT = 2, ROOTN = F32 ? 0 : 512, ROOTS = ROOTN * 32 / SS;
var EB = F32 ? 4 : 2;                                   // a FAT entry's bytes
var fatsz = 1, clusters;
for (;;) {
	clusters = Math.floor((PSEC - RES - NFAT * fatsz - ROOTS) / SPC);
	var need = Math.ceil((clusters + 2) * EB / SS);
	if (need <= fatsz) break;
	fatsz = need;
}
if (F32 ? clusters < 65525 : (clusters < 4085 || clusters >= 65525)) throw new Error('mkide: the wrong number of clusters for the FAT');
var img = Buffer.alloc(TOTAL * SS, 0);
// the partition table: one partition from sector 2048 (type 6 FAT16, &0C FAT32 with LBA)
var p = 0x1BE;
img[p + 1] = 0xFE; img[p + 2] = 0xFF; img[p + 3] = 0xFF;      // CHS: past the limits, LBA used
img[p + 4] = F32 ? 0x0C : 0x06; img[p + 5] = 0xFE; img[p + 6] = 0xFF; img[p + 7] = 0xFF;
img.writeUInt32LE(START, p + 8); img.writeUInt32LE(PSEC, p + 12);
img[510] = 0x55; img[511] = 0xAA;
// the boot sector
var B = START * SS;
img[B] = 0xEB; img[B + 1] = F32 ? 0x58 : 0x3C; img[B + 2] = 0x90;
img.write('MSWIN4.1', B + 3, 'latin1');
img.writeUInt16LE(SS, B + 11); img[B + 13] = SPC; img.writeUInt16LE(RES, B + 14); img[B + 16] = NFAT;
img.writeUInt16LE(ROOTN, B + 17); img[B + 21] = 0xF8;
img.writeUInt16LE(63, B + 24); img.writeUInt16LE(255, B + 26); img.writeUInt32LE(START, B + 28);
var X;
if (F32) {
	img.writeUInt32LE(PSEC, B + 32); img.writeUInt32LE(fatsz, B + 36);
	img.writeUInt32LE(2, B + 44);                       // the top folder: cluster 2
	img.writeUInt16LE(1, B + 48); img.writeUInt16LE(6, B + 50);   // FSInfo in 1, a copy of this in 6
	X = B + 64;
} else {
	img.writeUInt16LE(PSEC, B + 19); img.writeUInt16LE(fatsz, B + 22);
	X = B + 36;
}
img[X] = 0x80; img[X + 2] = 0x29; img.writeUInt32LE(0x20261127, X + 3);
img.write('CPCSPEECH  ', X + 7, 'latin1'); img.write(F32 ? 'FAT32   ' : 'FAT16   ', X + 18, 'latin1');
img[B + 510] = 0x55; img[B + 511] = 0xAA;
var FAT = B + RES * SS, ROOT = FAT + NFAT * fatsz * SS, DATA = ROOT + ROOTS * SS, CL = SPC * SS;
var fat = new Uint32Array(clusters + 2);
fat[0] = F32 ? 0x0FFFFFF8 : 0xFFF8; fat[1] = F32 ? 0x0FFFFFFF : 0xFFFF;
var END = F32 ? 0x0FFFFFFF : 0xFFFF, next = 2;
function chain(n) {                                    // n clusters, one after another
	var first = next;
	if (next + n > clusters + 2) throw new Error('mkide: the disc is full');
	for (var k = 0; k < n; k++) fat[next + k] = k == n - 1 ? END : next + k + 1;
	next += n;
	return first;
}
function at(cl) { return DATA + (cl - 2) * CL; }
// the top folder: FAT16 its own area; FAT32 a chain from cluster 2, big enough for every entry
var files = a.slice(1), nent = files.length + 1, rootcl = 0;
if (F32) rootcl = chain(Math.ceil(nent * 32 / CL));
else if (nent > ROOTN) throw new Error('mkide: too many files');
var de = 0;
function entry(name, ext, attr, cl, size) {
	var o = F32 ? at(rootcl) + de * 32 : ROOT + de * 32; de++;     // (the FAT32 folder's clusters follow on)
	img.write(name, o, 'latin1'); img.write(ext, o + 8, 'latin1'); img[o + 11] = attr;
	var date = ((2026 - 1980) << 9) | (11 << 5) | 27, time = 12 << 11;
	img.writeUInt16LE(time, o + 14); img.writeUInt16LE(date, o + 16); img.writeUInt16LE(date, o + 18);
	img.writeUInt16LE(cl >> 16, o + 20);
	img.writeUInt16LE(time, o + 22); img.writeUInt16LE(date, o + 24);
	img.writeUInt16LE(cl & 0xFFFF, o + 26); img.writeUInt32LE(size, o + 28);
}
entry('CPCSPEEC', 'H  ', 0x08, 0, 0);
var used = 0;
files.forEach(function (f) {
	var data = fs.readFileSync(f), n = path.basename(f).toUpperCase().split('.');
	if (n[0].length > 8 || (n[1] || '').length > 3) throw new Error('mkide: ' + f + ' is not an 8.3 name');
	var first = 0;
	if (data.length) {
		first = chain(Math.ceil(data.length / CL));
		data.copy(img, at(first));
	}
	entry((n[0] + '        ').slice(0, 8), ((n[1] || '') + '   ').slice(0, 3), 0x20, first, data.length);
	used += data.length;
});
for (var c = 0; c < NFAT; c++) for (var i = 0; i < fat.length; i++) {
	var o = FAT + c * fatsz * SS + i * EB;
	if (F32) img.writeUInt32LE(fat[i], o); else img.writeUInt16LE(fat[i], o);
}
if (F32) {
	var I = B + SS;                                     // FSInfo: the free clusters, the next free one
	img.writeUInt32LE(0x41615252, I); img.writeUInt32LE(0x61417272, I + 484);
	img.writeUInt32LE(clusters + 2 - next, I + 488); img.writeUInt32LE(next, I + 492);
	img.writeUInt32LE(0xAA550000, I + 508);
	img.copy(img, B + 6 * SS, B, B + 2 * SS);           // the copies: the boot sector and FSInfo
}
fs.writeFileSync(a[0], img);
console.log('mkide: ' + a[0] + ': ' + files.length + ' files, ' + Math.round(used / 1024) + 'K, ' + (F32 ? 'FAT32' : 'FAT16') + ', ' +
	clusters + ' clusters of ' + CL + ' bytes (' + (TOTAL * SS >> 20) + 'MB)');
