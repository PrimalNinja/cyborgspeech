// tools/nrlcheck.js - tools/nrl.js's phonemes against Greg Kennedy's Perl NRL (the rules' own
// implementation, with regular expressions) for every word of a text file.
// (c) 2026 Cyborg Unicorn Pty Ltd
//   node tools/nrlcheck.js words.txt path/to/NRL-TTP.pl     (needs perl)
'use strict';
var fs = require('fs'), cp = require('child_process'), path = require('path');
var nrl = require('./nrl.js');
var words = Array.from(new Set(fs.readFileSync(process.argv[2], 'utf8').toUpperCase().match(/[A-Z]{2,}/g))).sort();
var R = nrl.compile();
var perl = cp.execFileSync('perl', [process.argv[3], path.join(__dirname, '..', 'assets', 'nrl_rules.json')],
	{ input: words.join('\n') + '\n' }).toString();
// the Perl prints the whole input as one stream: its words end at "< >" (newlines become spaces)
var pw = perl.replace(/\//g, ' ').split('< >').map(function (s) { return s.trim().split(/\s+/).filter(Boolean).join(' '); });
var same = 0, diff = [];
words.forEach(function (w, i) {
	var mine = nrl.translate(R, w).map(function (c) { return nrl.ALL[c]; }).filter(function (p) { return p[0] != '_'; }).join(' ');
	if (mine == pw[i]) same++; else diff.push(w + ': ' + mine + ' | perl: ' + pw[i]);
});
console.log(words.length + ' words: ' + same + ' the same, ' + diff.length + ' different');
diff.slice(0, 30).forEach(function (d) { console.log('  ' + d); });
