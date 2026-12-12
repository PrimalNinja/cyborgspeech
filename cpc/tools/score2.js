// tools/score2.js - v2's clarity: test/sentences.txt said by tools/synth2.js with the options
// given, then scored by tools/clarity.py --phones (the share of phones a recogniser hears).
// (c) 2026 Cyborg Unicorn Pty Ltd
//   node tools/score2.js '{"out":"ay3","vgain":0.45,"comp":0.5}'      ('{"ideal":true}': no AY)
'use strict';
var fs = require('fs'), path = require('path'), os = require('os'), cp = require('child_process');
var s2 = require('./synth2.js');
var o = JSON.parse(process.argv[2] || '{}');
var dir = fs.mkdtempSync(path.join(os.tmpdir(), 'score2-')), list = [];
fs.readFileSync(path.join(__dirname, '..', 'test', 'sentences.txt'), 'utf8').trim().split('\n').forEach(function (t, i) {
	var f = path.join(dir, i + '.wav');
	s2.wav(f, s2.say(t, JSON.parse(JSON.stringify(o))).audio);
	list.push(f + '|' + t);
});
fs.writeFileSync(path.join(dir, 'list.txt'), list.join('\n') + '\n');
process.stdout.write(cp.execFileSync('python3', [path.join(__dirname, 'clarity.py'), path.join(dir, 'list.txt'), '--phones'], { encoding: 'utf8' }));
fs.rmSync(dir, { recursive: true, force: true });
