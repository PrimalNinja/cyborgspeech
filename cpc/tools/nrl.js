// tools/nrl.js - English text to phonemes with the NRL letter-to-sound rules (Elovitz, Johnson,
// McHugh and Shore, NRL Report 7948, 1976: public domain; the rules as JSON from Greg Kennedy's
// public domain p5-nrl-texttophoneme, assets/nrl_rules.json).
// (c) 2026 Cyborg Unicorn Pty Ltd
//
// The rules are compiled into the bytes the Z80 reads (rulesBinary), and translate() works on
// those bytes exactly as the Z80's code does, so the PC and the CPC give the same phonemes.
//
// A rule: LEFT[MATCH]RIGHT=/PHONEMES/. At each place in the text the rules for its character are
// tried in order; the first whose MATCH is there, with LEFT before it and RIGHT after it, gives
// its phonemes, and the place moves past MATCH. In LEFT and RIGHT:
//   letters, ' and space  themselves
//   #  one or more vowels (AEIOUY)       :  any number of consonants (none too)
//   ^  one consonant                     .  one voiced consonant (BDVGJLMNRWZ)
//   +  E, I or Y                         %  a suffix: E, ER, ES, ED, ELY, ING (RIGHT only)
//   &  S C G Z X J CH SH                 @  T S R D L Z N J TH CH SH
//
//   node tools/nrl.js "some text"     the phonemes
'use strict';
var fs = require('fs'), path = require('path');

// the phonemes, in code order (the allophones' order in the ROMs), then the pauses
var PHONEMES = ['AA', 'AE', 'AH', 'AO', 'AW', 'AX', 'AY', 'EH', 'ER', 'EY', 'IH', 'IY', 'OW', 'OY', 'UH', 'UW',
	'B', 'CH', 'D', 'DH', 'F', 'G', 'HH', 'JH', 'K', 'L', 'M', 'N', 'NX', 'P', 'R', 'S', 'SH', 'T', 'TH', 'V',
	'W', 'WH', 'Y', 'Z', 'ZH'];
var PAUSES = ['_WORD', '_COMMA', '_STOP', '_ASK'];
var ALL = PHONEMES.concat(PAUSES);
var CODE = {}; ALL.forEach(function (p, i) { CODE[p] = i; });
var OUTSYM = { '< >': '_WORD', '<->': '_WORD', '<,>': '_COMMA', '<.>': '_STOP', '<?>': '_ASK' };

function compile(file) {
	var json = JSON.parse(fs.readFileSync(file || path.join(__dirname, '..', 'assets', 'nrl_rules.json'), 'utf8'));
	var groups = {};                       // 'A'..'Z', and '*' for the rest
	var nrules = 0;
	Object.keys(json).forEach(function (k) {
		json[k].forEach(function (line) {
			var m = /^([^\[]*)\[([^\]]+)\]([^=]*)=\/(.*)\/$/.exec(line);
			if (!m) throw new Error('nrl: rule? ' + line);
			var left = m[1], match = m[2], right = m[3], out = m[4];
			var codes = [];
			out.replace(/<[^>]*>|[A-Z]+/g, function (t) {
				if (OUTSYM[t]) codes.push(CODE[OUTSYM[t]]);
				else if (CODE[t] !== undefined) codes.push(CODE[t]);
				else throw new Error('nrl: phoneme? ' + t + ' in ' + line);
			});
			var g = /[A-Z]/.test(match[0]) ? match[0] : '*';
			(groups[g] = groups[g] || []).push({ left: left, match: match, right: right, codes: codes, src: line });
			nrules++;
		});
	});
	// the bytes: 27 group addresses (A-Z, then the rest), then the groups; a rule is
	// [len][LEFT backwards][len][MATCH][len][RIGHT][len][codes], a group ends with 255
	var keys = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ*'.split('');
	var body = [], offs = [];
	keys.forEach(function (k) {
		offs.push(body.length);
		(groups[k] || []).forEach(function (r) {
			var L = r.left.split('').reverse();
			body.push(L.length); L.forEach(function (c) { body.push(c.charCodeAt(0)); });
			body.push(r.match.length); r.match.split('').forEach(function (c) { body.push(c.charCodeAt(0)); });
			body.push(r.right.length); r.right.split('').forEach(function (c) { body.push(c.charCodeAt(0)); });
			body.push(r.codes.length); r.codes.forEach(function (c) { body.push(c); });
		});
		body.push(255);
	});
	return { offs: offs, body: Buffer.from(body), rules: nrules };
}

// the text made ready, as the Z80 does it: capitals, digits said as words, a space round every
// run of other characters, spaces squeezed to one, a space at each end. At most 250 characters
var DIGITS = ['ZERO', 'ONE', 'TWO', 'THREE', 'FOUR', 'FIVE', 'SIX', 'SEVEN', 'EIGHT', 'NINE'];
function prepare(text) {
	var s = '';
	text.toUpperCase().split('').forEach(function (c) {
		if (c >= '0' && c <= '9') c = ' ' + DIGITS[+c] + ' ';
		else if (!(c >= 'A' && c <= 'Z') && c != ' ') c = ' ' + c + ' ';
		s += c;
	});
	s = (' ' + s + ' ').replace(/[\t\r\n]/g, ' ').replace(/ +/g, ' ');
	return s.slice(0, 250);
}

function isVowel(c) { return 'AEIOUY'.indexOf(c) >= 0 && c != ''; }
function isCons(c) { return c != '' && 'BCDFGHJKLMNPQRSTVWXZ'.indexOf(c) >= 0; }

// the choices a context character allows: the places it can leave the text at, longest first
// where it can take more or fewer (":" and "#"), in the rules' order where it is a list (& @ %).
// dir: +1 forwards (RIGHT), -1 backwards (LEFT). Matching tries them in turn (backtracking), as
// the rules' regular expressions do
var SUFFIX = ['ER', 'E', 'ES', 'ED', 'ING', 'ELY'];
var AMP = ['S', 'C', 'G', 'Z', 'X', 'J', 'CH', 'SH'];
var AT = ['T', 'S', 'R', 'D', 'L', 'Z', 'N', 'J', 'TH', 'CH', 'SH'];
function at(t, p) { return p >= 0 && p < t.length ? t[p] : ''; }
// does the text have the string s ending at p (backwards) / starting at p (forwards)?
function has(t, p, s, dir) {
	var start = dir > 0 ? p : p - s.length + 1;
	return start >= 0 && t.substr(start, s.length) == s;
}
function choices(t, p, c, dir) {
	var r = [], q, ch = at(t, p);
	switch (c) {
	case '#':
		if (!isVowel(ch)) return r;
		q = p; while (isVowel(at(t, q))) q += dir;
		for (; q != p; q -= dir) r.push(q);           // all of the vowels first, then fewer
		return r;
	case ':':
		q = p; while (isCons(at(t, q))) q += dir;
		for (; q != p; q -= dir) r.push(q);
		r.push(p);                                    // none at all, last
		return r;
	case '^': return isCons(ch) ? [p + dir] : r;
	case '.': return ch && 'BDVGJLMNRWZ'.indexOf(ch) >= 0 ? [p + dir] : r;
	case '+': return ch && 'EIY'.indexOf(ch) >= 0 ? [p + dir] : r;
	case '&': case '@': case '%':
		var list = c == '&' ? AMP : c == '@' ? AT : SUFFIX;
		if (c == '%' && dir < 0) return r;
		list.forEach(function (s) { if (has(t, p, s, dir)) r.push(p + dir * s.length); });
		return r;
	default: return ch === c ? [p + dir] : r;
	}
}
function ctxMatch(t, p, pat, i, dir) {
	if (i == pat.length) return true;
	var ch = choices(t, p, pat[i], dir);
	for (var k = 0; k < ch.length; k++) if (ctxMatch(t, ch[k], pat, i + 1, dir)) return true;
	return false;
}
// LEFT (stored backwards): from the place before MATCH, backwards
function leftMatch(t, pos, pat) { return ctxMatch(t, pos - 1, pat, 0, -1); }
// RIGHT: from the place after MATCH, forwards
function rightMatch(t, pos, pat) { return ctxMatch(t, pos, pat, 0, 1); }

// translate: text -> phoneme codes, reading the compiled bytes
function translate(R, text) {
	var t = prepare(text), out = [], pos = 1, b = R.body;
	while (pos < t.length) {
		var ch = t[pos];
		var g = (ch >= 'A' && ch <= 'Z') ? ch.charCodeAt(0) - 65 : 26;
		var r = R.offs[g], done = false;
		while (b[r] != 255) {
			var ln = b[r], L = b.toString('latin1', r + 1, r + 1 + ln); r += 1 + ln;
			var mn = b[r], M = b.toString('latin1', r + 1, r + 1 + mn); r += 1 + mn;
			var rn = b[r], Rr = b.toString('latin1', r + 1, r + 1 + rn); r += 1 + rn;
			var pn = b[r], P = Array.from(b.subarray(r + 1, r + 1 + pn)); r += 1 + pn;
			if (t.substr(pos, mn) == M && rightMatch(t, pos + mn, Rr) && leftMatch(t, pos, L)) {
				P.forEach(function (c) { out.push(c); });
				pos += mn; done = true; break;
			}
		}
		if (!done) pos++;                  // no rule: the character is skipped
	}
	return out;
}

module.exports = { compile: compile, translate: translate, prepare: prepare, PHONEMES: PHONEMES, PAUSES: PAUSES, ALL: ALL, CODE: CODE };

if (require.main === module) {
	var R = compile();
	var codes = translate(R, process.argv.slice(2).join(' '));
	console.log(codes.map(function (c) { return ALL[c]; }).join(' '));
}
