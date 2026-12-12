// tools/mkrules.js - build/gen/rules.inc alone: the NRL rules as the Z80 reads them (src/core.asm),
// written exactly as tools/mkspeech.js writes it (that also makes the v1 allophone ROMs).
// (c) 2026 Cyborg Unicorn Pty Ltd - MIT License
//
//   node tools/mkrules.js
'use strict';
var fs = require('fs'), path = require('path');
var nrl = require('./nrl.js');
var GEN = path.join(__dirname, '..', 'build', 'gen');
fs.mkdirSync(GEN, { recursive: true });
var R = nrl.compile(), i;
var rr = ['; build/gen/rules.inc - made by tools/mkrules.js (as tools/mkspeech.js makes it) from assets/nrl_rules.json (' + R.rules + ' rules)',
	'PH_WORD EQU ' + nrl.CODE._WORD, 'PH_COMMA EQU ' + nrl.CODE._COMMA, 'PH_STOP EQU ' + nrl.CODE._STOP, 'PH_ASK EQU ' + nrl.CODE._ASK,
	'rules_groups:'];
R.offs.forEach(function (o) { rr.push('            dw rules_body+' + o); });
rr.push('rules_body:');
for (i = 0; i < R.body.length; i += 16) rr.push('            db ' + Array.from(R.body.subarray(i, i + 16)).join(','));
fs.writeFileSync(path.join(GEN, 'rules.inc'), rr.join('\n') + '\n');
console.log('mkrules: build/gen/rules.inc (' + R.rules + ' rules, ' + R.body.length + ' bytes)');
