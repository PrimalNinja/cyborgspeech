// tools/synth2.js - CPC SPEECH v2 on the PC: text to speech by formant synthesis, made the way the
// CPC will make it, to hear and measure before any Z80 is written.
// (c) 2026 Cyborg Unicorn Pty Ltd
//
//   text -> words -> phonemes with stress (CMUdict, else the NRL rules)
//        -> elements (rsynth's Holmes-Mattingly-Shearme table, assets/v2/Elements.def, LGPL)
//           with lengths from stress and position
//        -> frames of 10 ms: formants, amplitudes, voicing, noise, each sliding from element to
//           element by the elements' ranks (which one shapes the boundary) - Holmes' method
//        -> pitch: a falling line, raised on stressed syllables, falling or rising at the end
//        -> sound, the CPC's way: at each pitch pulse three damped sines start again (F1-F3,
//           their amplitudes and decays from the frame); their sum is AY channel A's volume each
//           sample (7812.5 Hz); the hiss is the AY's own noise generator on channel C, its
//           volume and noise period set each frame
//
//   node tools/synth2.js "text" out.wav [--voice=paul|harry|betty|kit] [--mood=plain|happy|sad|angry]
//       [--out=ay1|ay2|ay3] [--ideal] [--json={...more options}]
//     --out: ay1 one AY channel (16 steps) + the AY noise on C (any CPC, the CPU writing);
//            ay3 three channels on the ladder (46 steps), the hiss mixed in (a Plus, the DMA)
//     --ideal: the same frames with no AY (no steps, white noise), what the synth itself makes
//     --json: {"vgain":0.45,"comp":0.5,...} the output stage's settings
'use strict';
var fs = require('fs'), path = require('path');
var nrl = require('./nrl.js');
var ROOT = path.join(__dirname, '..');
var FS = 7812.5, FRAME = 78;                       // samples a frame: 9.98 ms

// ---- the elements (rsynth's table) ----
var PN = ['fn', 'f1', 'f2', 'f3', 'b1', 'b2', 'b3', 'pn', 'a2', 'a3', 'a4', 'a5', 'a6', 'ab', 'av', 'avc', 'asp', 'af'];
function loadElements() {
	var src = fs.readFileSync(path.join(ROOT, 'assets', 'v2', 'Elements.def'), 'latin1').replace(/\/\*[\s\S]*?\*\//g, '');
	var E = {}, list = [], re = /\{"([^"]+)",\s*(\d+),\s*(\d+),\s*(\d+),"[^"]*","[^"]*",([^,]*),\s*\{([\s\S]*?)\}\s*\}/g, m;
	while ((m = re.exec(src))) {
		var ps = [], pr = /\{\s*([-\d.]+),\s*([-\d.]+),\s*([-\d.]+),\s*([-\d.]+),\s*([-\d.]+)\}/g, q;
		while ((q = pr.exec(m[6] + "}"))) ps.push({ stdy: +q[1], prop: +q[2], ed: +q[3], id: +q[4], rk: +q[5] });
		var e = { name: m[1], rk: +m[2], du: +m[3], ud: +m[4], feat: m[5], p: ps, idx: list.length };
		E[e.name] = e; list.push(e);
	}
	return { E: E, list: list };
}
var EL = loadElements();

// ---- words to phonemes ----
var CMU = null;
function cmu() {
	if (CMU) return CMU;
	CMU = {};
	fs.readFileSync(path.join(ROOT, 'assets', 'v2', 'cmudict.dict'), 'latin1').split('\n').forEach(function (l) {
		var i = l.indexOf(' ');
		if (i < 0) return;
		var w = l.slice(0, i);
		if (w.indexOf('(') >= 0) return;                 // the first pronunciation only
		CMU[w] = l.slice(i + 1).replace(/#.*/, '').trim().split(' ');
	});
	return CMU;
}
// NRL's codes to ARPAbet with a guessed stress (the first vowel of the word stressed)
function nrlWord(w) {
	var codes = nrl.translate(nrl.compile(), w), out = [], first = true;
	codes.forEach(function (c) {
		var n = nrl.PHONEMES[c];
		if (!n) return;
		if (n == 'AX') n = 'AH';
		if (n == 'NX') n = 'NG';
		if (n == 'WH') n = 'W';
		if (/^[AEIOU]/.test(n)) { out.push(n + (first ? '1' : '0')); first = false; }
		else out.push(n);
	});
	return out;
}
var NUM = ['zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine'];
// text -> [{w, ph:[ARPAbet with stress digits]} | {pause:',' '.' '?' '!'}]
function toPhonemes(text, useDict) {
	var toks = text.toLowerCase().replace(/[0-9]/g, function (d) { return ' ' + NUM[d] + ' '; })
		.match(/[a-z']+|[,.?!;:]/g) || [], out = [];
	toks.forEach(function (t) {
		if (/^[,.?!;:]$/.test(t)) out.push({ pause: t == ';' || t == ':' ? ',' : t });
		else {
			var d = useDict !== false && cmu()[t];
			out.push({ w: t, ph: d ? d.slice() : nrlWord(t.replace(/'/g, '')), dict: !!d });
		}
	});
	return out;
}

// ---- phonemes to elements (rsynth's phtoelm.def, ARPAbet side) ----
var PH2EL = {
	AA: ['AR'], AE: ['AA'], AH: ['U'], AO: ['AW'], AW: ['AI', 'OV'], AY: ['IE', 'I'], EH: ['EH'], ER: ['ER'],
	EY: ['AI', 'I'], IH: ['I'], IY: ['EE'], OW: ['OA', 'OV'], OY: ['OI', 'I'], UH: ['OO'], UW: ['UU'],
	B: ['B', 'BY', 'BZ'], CH: ['T', 'CH'], D: ['D', 'DY', 'DZ'], DH: ['DH'], F: ['F'], G: ['G', 'GY', 'GZ'],
	HH: ['H'], JH: ['D', 'DY', 'DZ', 'ZH', 'ZH'], K: ['K', 'KY', 'KZ'], L: ['L'], M: ['M'], N: ['N'],
	NG: ['NG'], P: ['P', 'PY', 'PZ'], R: ['R'], S: ['S'], SH: ['SH'], T: ['T', 'TY', 'TZ'], TH: ['TH'],
	V: ['V'], W: ['W'], Y: ['Y'], Z: ['Z'], ZH: ['ZH']
};
var LONGV = { AA: 1, AO: 1, ER: 1, IY: 1, UW: 1 };
// words -> [{e: element, dur: frames, stress, word: index, last: in the phrase's last word}]
function toElements(items, speed) {
	var seq = [{ e: EL.E.Q, dur: 6, stress: 0 }], wi = 0;
	speed = speed || 1;
	// which words end a phrase (the last word before a pause or the end), and how
	var ends = {};
	for (var i = 0; i < items.length; i++) if (items[i].ph) {
		var j = i + 1;
		while (j < items.length && !items[j].ph && !items[j].pause) j++;
		if (j >= items.length) ends[i] = '.';
		else if (items[j].pause) ends[i] = items[j].pause;
	}
	items.forEach(function (it, i) {
		if (it.pause) {
			seq.push({ e: EL.E.Q, dur: it.pause == ',' ? 14 : 24, stress: 0, pause: it.pause });
			return;
		}
		it.ph.forEach(function (p, k) {
			var base = p.replace(/[0-2]$/, ''), st = /[0-2]$/.test(p) ? +p.slice(-1) : -1;
			var els = PH2EL[base];
			if (!els) return;
			var lastSyl = ends[i] && !it.ph.slice(k + 1).some(function (q) { return /[0-2]$/.test(q); });
			els.forEach(function (n, m) {
				var e = EL.E[n], d;
				if (/vwl/.test(e.feat)) {
					// stressed: its full length; secondary: between; unstressed: short
					d = st == 1 ? e.du : st == 2 ? (e.du + e.ud) / 2 : e.ud;
					if (LONGV[base] && st >= 1) d *= 1.15;
					if (lastSyl) d *= 1.4;                     // phrase-final lengthening
				} else d = e.du;
				seq.push({ e: e, dur: Math.max(1, Math.round(d / speed)), stress: st > 0 ? (st == 1 ? 2 : 1) : 0, word: wi,
					end: ends[i] && lastSyl ? ends[i] : null, vowel: /vwl/.test(e.feat) });
			});
		});
		wi++;
	});
	seq.push({ e: EL.E.Q, dur: 8, stress: 0 });
	seq.push({ e: EL.E.END, dur: 2, stress: 0 });
	return seq;
}

// ---- elements to frames: Holmes' transitions (rsynth's holmes.c, rsynth_interpolate) ----
function lin(a, b, t, d) { return t <= 0 ? a : t >= d ? b : a + (b - a) * t / d; }
function trans(a, b, i, ext) {          // the boundary between a and b, a dominating
	var t = ext ? a.p[i].ed : a.p[i].id;
	return t ? { t: t, v: a.p[i].stdy * (1 - a.p[i].prop / 100) + b.p[i].stdy * a.p[i].prop / 100 } : { t: 0, v: b.p[i].stdy };
}
function interp(s, e, mid, t, d) {
	var steady = d - (s.t + e.t);
	if (steady >= 0) {
		if (t < s.t) return lin(s.v, mid, t, s.t);
		t -= s.t;
		return t <= steady ? mid : lin(mid, e.v, t - steady, e.t);
	}
	var f = 1 - t / d;
	return f * lin(s.v, mid, t, s.t) + (1 - f) * lin(e.v, mid, d - t, e.t);
}
function toFrames(seq) {
	var frames = [], le = EL.E.END, flt = le.p.map(function (q) { return q.stdy; });
	seq.forEach(function (s, k) {
		var ce = s.e, ne = k + 1 < seq.length ? seq[k + 1].e : EL.E.END, st = [], en = [];
		for (var i = 0; i < PN.length; i++) {
			st[i] = ce.p[i].rk > le.p[i].rk ? trans(ce, le, i, 0) : trans(le, ce, i, 1);
			en[i] = ne.p[i].rk > ce.p[i].rk ? trans(ne, ce, i, 1) : trans(ce, ne, i, 0);
		}
		for (var t = 0; t < s.dur; t++) {
			var f = { el: ce.name, seg: s };
			for (i = 0; i < PN.length; i++) {
				flt[i] = 0.5 * interp(st[i], en[i], ce.p[i].stdy, t, s.dur) + 0.5 * flt[i];
				f[PN[i]] = flt[i];
			}
			if (GAINS) for (var g = 0; g < 3; g++) {           // the fitted gains: as their formant moves
				var gi = 18 + g, sg = st[1 + g], eg = en[1 + g];
				var gs = GAINS[ce.name][g], gl = GAINS[le.name][g], gn = GAINS[ne.name][g];
				var gst = { t: sg.t, v: ce.p[1 + g].rk > le.p[1 + g].rk ? gs * (1 - ce.p[1 + g].prop / 100) + gl * ce.p[1 + g].prop / 100 : gl * (1 - le.p[1 + g].prop / 100) + gs * le.p[1 + g].prop / 100 };
				var gen = { t: eg.t, v: ne.p[1 + g].rk > ce.p[1 + g].rk ? gn * (1 - ne.p[1 + g].prop / 100) + gs * ne.p[1 + g].prop / 100 : gs * (1 - ce.p[1 + g].prop / 100) + gn * ce.p[1 + g].prop / 100 };
				if (!sg.t) gst.v = gs; if (!eg.t) gen.v = gn;
				flt[gi] = 0.5 * interp(gst, gen, gs, t, s.dur) + 0.5 * (flt[gi] === undefined ? gs : flt[gi]);
				f['g' + (g + 1)] = flt[gi];
			}
			frames.push(f);
		}
		le = ce;
	});
	return frames;
}

// ---- fitted formant gains: each element's steady F1-F3 levels made to match the cascade's
var GAINS = null;
function fitGains() {
	var gf = path.join(ROOT, 'assets', 'v2', 'gains.json');
	if (fs.existsSync(gf)) { GAINS = JSON.parse(fs.readFileSync(gf, 'utf8')); return; }
	GAINS = {};
	var voice = VOICES.paul;
	function levels(x, F) {
		// each formant's level: the largest harmonic within 70 Hz of it (a plain DFT there)
		var a = 1000, b = 4500, out = [];
		F.forEach(function (Fn) {
			var best = 1e-12;
			for (var f = Math.max(40, Fn - 70); f <= Math.min(3850, Fn + 70); f += 10) {
				var re = 0, im = 0;
				for (var i = a; i < b; i++) { var w = 0.5 - 0.5 * Math.cos(2 * Math.PI * (i - a) / (b - a)); re += x[i] * w * Math.cos(2 * Math.PI * f * i / FS); im += x[i] * w * Math.sin(2 * Math.PI * f * i / FS); }
				best = Math.max(best, Math.hypot(re, im));
			}
			out.push(20 * Math.log10(best));
		});
		return out;
	}
	EL.list.forEach(function (e) {
		var fr = { seg: {} };
		PN.forEach(function (k, i) { fr[k] = e.p[i].stdy; });
		var F = [fr.f1, fr.f2, fr.f3];
		var g = formantAmps(fr).map(function (v) { return 20 * Math.log10(v); });
		if (fr.av <= 0 && fr.avc <= 0 || F[2] > 3800) { GAINS[e.name] = g; return; }
		fr.av = 60; fr.avc = 0;
		var frames = []; for (var i = 0; i < 60; i++) frames.push(fr);
		var f0 = frames.map(function () { return 120; });
		var want = levels(renderCascade(frames, f0, voice).x, F);
		for (var it = 0; it < 6; it++) {
			fr.g1 = g[0]; fr.g2 = g[1]; fr.g3 = g[2];
			var got = levels(render(frames, f0, voice, {}).voiced, F);
			for (var n = 1; n < 3; n++) g[n] += 0.8 * ((want[n] - want[0]) - (got[n] - got[0]));
		}
		delete fr.g1;
		GAINS[e.name] = g.map(function (v) { return Math.round(v * 10) / 10; });
	});
	fs.writeFileSync(gf, JSON.stringify(GAINS, null, 0) + '\n');
}

// ---- pitch: declination, stress, the end ----
var VOICES = {
	paul: { f0: 118, range: 1.0, head: 1.0, breath: 0.0 },
	harry: { f0: 82, range: 0.7, head: 0.88, breath: 0.05 },
	betty: { f0: 205, range: 1.2, head: 1.15, breath: 0.15 },
	kit: { f0: 290, range: 1.3, head: 1.3, breath: 0.1 }
};
// moods: the pitch's height and swing, the speed, the breath
var MOODS = {
	plain: { f0: 1, range: 1, speed: 1, breath: 0 },
	happy: { f0: 1.18, range: 1.6, speed: 1.1, breath: 0 },
	sad: { f0: 0.85, range: 0.35, speed: 0.82, breath: 0.25 },
	angry: { f0: 1.05, range: 1.4, speed: 1.15, breath: 0.1 }
};
function pitch(frames, voice) {
	var n = frames.length, out = [], cur = null;
	// a target per frame: a line falling over the phrase; stressed vowels raised; the last
	// stressed syllable of a phrase falling (statement) or rising (question)
	var f0 = voice.f0, r = voice.range;
	var phraseStart = 0;
	for (var i = 0; i < n; i++) {
		var s = frames[i].seg, pos = (i - phraseStart) / Math.max(1, n - phraseStart);
		var t = f0 * (1.08 - 0.18 * pos * r);
		if (s.vowel && s.stress) t *= 1 + 0.12 * r * s.stress / 2;
		if (s.end == '?' && s.vowel) t = f0 * (1 + 0.35 * r);
		if ((s.end == '.' || s.end == '!') && s.vowel) t = f0 * (0.8 - 0.05 * r);
		if (s.end == ',' && s.vowel) t = f0 * (1 + 0.12 * r);
		if (s.pause) phraseStart = i;
		cur = cur === null ? t : cur + (t - cur) * 0.25;     // glide to it
		out.push(cur);
	}
	return out;
}

// ---- the CPC synth ----
var opts_mid = 0.45;
var AMP = [0, 836, 1212, 1773, 2619, 3875, 5397, 8823, 10392, 16706, 23339, 29292, 36969, 46421, 55195, 65535].map(function (v) { return v / 65535; });
function db(x) { return Math.pow(10, x / 20); }
// a vowel's three formant amplitudes, the way a cascade synth's spectrum has them: each formant's
// peak gain through the three resonators (the CPC gets these per element from a table)
function resGain(F, B, f) {
	var w = f / F, q = B / F;
	return 1 / Math.sqrt(Math.pow(1 - w * w, 2) + Math.pow(q * w, 2));
}
function formantAmps(fr) {
	var F = [fr.f1, fr.f2, fr.f3], B = [fr.b1, fr.b2, fr.b3], out = [];
	for (var n = 0; n < 3; n++) {
		var g = 1;
		for (var k = 0; k < 3; k++) g *= resGain(F[k], B[k], F[n]);
		out.push(g / (F[n] / 500));                   // and the glottal pulse's fall with frequency
	}
	return out;
}
function render(frames, f0s, voice, opts) {
	opts = opts || {};
	var N = frames.length * FRAME, vo = new Float64Array(N), noiseVol = [], noisePer = [];
	var head = voice.head, phase = [0, 0, 0], env = [0, 0, 0], since = 1e9, period = FS / f0s[0];
	var ampsV = [0, 0, 0], decay = [0, 0, 0], freq = [0, 0, 0], oenv = [0, 0, 0], ophase = [0, 0, 0], odecay = [0, 0, 0], env2 = [0, 0, 0];
	for (var fi = 0; fi < frames.length; fi++) {
		var fr = frames[fi], av = Math.max(fr.av, fr.avc * 0.85);
		// loudness squeezed: quiet voiced sounds (nasals, voiced fricatives, weak syllables) lifted
		// towards the loud ones, so the AY's coarse steps don't flatten them
		if (opts.comp && av > 0) av = 62 - (62 - av) * opts.comp;
		var fa = formantAmps(fr), voiced = db(av - 60) * 0.55;
		// a damped sine of amplitude A peaks at about A / B in its spectrum: so each formant's
		// amplitude is the cascade's peak there times its bandwidth
		var Bw = [fr.b1, fr.b2, fr.b3], Fq = [fr.f1, fr.f2, fr.f3], famp = [];
		if (fr.g1 !== undefined && !opts.nofit) famp = [db(fr.g1), db(fr.g2), db(fr.g3)];   // fitted (fitGains)
		else for (var q = 0; q < 3; q++) famp.push(opts.bscale ? fa[q] * Bw[q] / Fq[q] : fa[q]);
		var fsum = Math.max(1e-9, Math.abs(famp[0]) + Math.abs(famp[1]) + Math.abs(famp[2]));
		for (q = 0; q < 3; q++) famp[q] = famp[q] / fsum * 2.2;
		// the noise for this frame: frication (af) and aspiration (asp) - the AY's noise channel
		var pk = Math.max(fr.a2, fr.a3, fr.a4, fr.a5, fr.a6, fr.ab);
		var fric = fr.af > 0 && pk > 1 ? db(fr.af - 60) * db(pk - (opts.fricRef || 40)) : 0;
		var asp = (fr.af > 0 && pk > 1 ? 0 : db(fr.asp - 60) * 0.35) + voice.breath * voiced * 0.5;
		noiseVol.push(Math.min(1, (fric * 0.9 + asp * 0.6) * (opts.noiseGain || 1)));
		// its colour: the higher the frication's formants, the shorter the noise period
		var hi = fr.af > 0 ? (fr.a4 + fr.a5 + fr.a6) - (fr.a2) : -20;
		noisePer.push(hi > 20 ? 1 : hi > 5 ? 2 : hi > -10 ? 4 : 6);
		for (var k = 0; k < FRAME; k++) {
			var i = fi * FRAME + k;
			var f0 = f0s[fi];
			if (since >= period) {                        // a glottal pulse: the formants start again
				since = 0; period = FS / f0;
				for (var n = 0; n < 3; n++) {
					freq[n] = [fr.f1, fr.f2, fr.f3][n] * head;
					env[n] = voiced * famp[n] * (opts.alt === false ? 1 : [1, -1, 1][n]);
					decay[n] = Math.exp(-Math.PI * [fr.b1, fr.b2, fr.b3][n] / FS);
					if (opts.overlap) { oenv[n] = env2[n]; ophase[n] = phase[n]; odecay[n] = decay[n]; }
					if (!opts.keepPhase) phase[n] = opts.spread ? -[0, 1, 2][n] * opts.spread * freq[n] / FS : 0;
				}
			}
			var v = 0;
			for (n = 0; n < 3; n++) {
				if (freq[n] < FS / 2) {
					if (phase[n] >= 0) v += env[n] * Math.sin(2 * Math.PI * phase[n]);
					if (opts.overlap) { v += oenv[n] * Math.sin(2 * Math.PI * ophase[n]); ophase[n] += freq[n] / FS; oenv[n] *= odecay[n]; }
				}
				phase[n] += freq[n] / FS;
				if (phase[n] > 0) env[n] *= decay[n];
				env2[n] = env[n];
			}
			vo[i] = v;
			since++;
		}
	}
	return { voiced: vo, noiseVol: noiseVol, noisePer: noisePer };
}
// to sound: the AY (channel A's volume each sample, channel C noise), or ideal
function toAudio(r, ideal, rate, mode) {
	rate = rate || 62500;
	mode = mode || 'ay1';                              // the AY's noise clock (1 MHz / 16)
	var N = r.voiced.length, per = rate / FS, out = new Float64Array(Math.ceil(N * per));
	var lfsr = 1, npc = 0, seed = 1;
	// channel A: the voiced sum to a volume (mid 0.5 of full: one channel's DAC, log steps)
	// ay1: channel A alone (16 log steps); ay2: A and B on the ladder (31 steps, 0-2)
	var lv = [0], lad = [[0, 0]], ca = 0, cb = 0;
	while (ca < 15 || cb < 15) {
		var x1 = ca < 15 ? AMP[ca + 1] + AMP[cb] : 9, x2 = cb < 15 ? AMP[ca] + AMP[cb + 1] : 9;
		if (x1 <= x2) ca++; else cb++;
		lad.push([ca, cb]); lv.push(AMP[ca] + AMP[cb]);
	}
	var lv3 = [0], s3 = [0, 0, 0];
	while (s3[0] + s3[1] + s3[2] < 45) {
		var bb = null;
		for (var cc = 0; cc < 3; cc++) if (s3[cc] < 15) { var w3 = s3.slice(); w3[cc]++; var l3 = AMP[w3[0]] + AMP[w3[1]] + AMP[w3[2]]; if (!bb || l3 < bb.l) bb = { l: l3, w: w3 }; }
		s3 = bb.w; lv3.push(bb.l);
	}
	var levels = mode == 'ay3' ? lv3 : mode == 'ay2' ? lv : AMP, top = mode == 'ay3' ? 3 : mode == 'ay2' ? 2 : 1, mid = (opts_mid || 0.45) * top;
	var dig = mode == 'ay3', rnd = 12345;
	var volA = new Float64Array(N), clip = 0;
	for (var i = 0; i < N; i++) {
		var want = mid + r.voiced[i] * top;
		if (dig) {                                     // the hiss as numbers (a 16-bit LFSR)
			rnd = (rnd >> 1) ^ (-(rnd & 1) & 0xB400);
			want += ((rnd & 255) / 128 - 1) * r.noiseVol[Math.floor(i / FRAME)] * 0.5 * top;
		}
		if (want < 0 || want > top) clip++;
		want = Math.max(0, Math.min(top, want));
		var best = 0;
		for (var v = 0; v < levels.length; v++) if (Math.abs(levels[v] - want) < Math.abs(levels[best] - want)) best = v;
		volA[i] = levels[best];
	}
	toAudio.clip = clip / N;
	var mean = 0;
	for (var j = 0; j < out.length; j++) {
		var si = Math.min(N - 1, Math.floor(j / per)), fi = Math.floor(si / FRAME);
		var a = ideal || toAudio.idealVoice ? 0.45 * (mode == 'ay2' ? 2 : 1) + r.voiced[si] : volA[si];
		// the noise: a 17-bit LFSR clocked every noise period
		if (++npc >= r.noisePer[fi]) { npc = 0; var bit = (lfsr ^ (lfsr >> 3)) & 1; lfsr = (lfsr >> 1) | (bit << 16); }
		var nv = dig ? 0 : r.noiseVol[fi], c;
		if (ideal || toAudio.idealNoise) { seed = (seed * 1103515245 + 12345) & 0x7fffffff; c = (seed / 0x3fffffff - 1) * nv * 0.5; }
		else {
			var lv = 0; for (v = 0; v < 16; v++) if (Math.abs(AMP[v] - nv) < Math.abs(AMP[lv] - nv)) lv = v;
			c = (lfsr & 1) ? AMP[lv] : 0;
		}
		out[j] = a + c;
		mean += out[j];
	}
	mean /= out.length;
	for (j = 0; j < out.length; j++) out[j] -= mean;
	return { x: out, rate: rate };
}
// a reference: the same frames through a cascade of three resonators (Klatt's way, in floating
// point), driven by a glottal pulse train, plus white noise for the hiss
function renderCascade(frames, f0s, voice) {
	var N = frames.length * FRAME, out = new Float64Array(N), st = [[0, 0], [0, 0], [0, 0]], since = 1e9, per = 100, g1 = 0, g2 = 0;
	for (var fi = 0; fi < frames.length; fi++) {
		var fr = frames[fi], F = [fr.f1, fr.f2, fr.f3], Bw = [fr.b1, fr.b2, fr.b3], co = [];
		for (var n = 0; n < 3; n++) {
			var r = Math.exp(-Math.PI * Bw[n] / FS), c = -r * r, b = 2 * r * Math.cos(2 * Math.PI * F[n] * voice.head / FS);
			co.push([1 - b - c, b, c]);
		}
		var av = db(Math.max(fr.av, fr.avc * 0.85) - 60), nz = db(fr.af - 60) * 0.3 * Math.max(db(fr.a3 - 30), db(fr.a4 - 30), db(fr.a5 - 30), db(fr.a6 - 30)) + db(fr.asp - 60) * 0.1;
		if (fr.af > 0 && Math.max(fr.a2, fr.a3, fr.a4, fr.a5, fr.a6) <= 0) nz = db(fr.asp - 60) * 0.1;
		for (var k = 0; k < FRAME; k++) {
			var x = 0;
			if (since >= per) { since = 0; per = FS / f0s[fi]; x = av; }
			since++;
			g1 = x + 0.9 * g1; g2 = g1 + 0.0 * g2;          // a softened pulse (low-pass)
			var y = g1 * 0.1;
			for (n = 0; n < 3; n++) {
				var yn = co[n][0] * y + co[n][1] * st[n][0] + co[n][2] * st[n][1];
				st[n][1] = st[n][0]; st[n][0] = yn; y = yn;
			}
			out[fi * FRAME + k] = y + (Math.random() * 2 - 1) * nz;
		}
	}
	return { x: out, rate: FS };
}
function wav(file, a) {
	var n = a.x.length, b = Buffer.alloc(44 + n * 2), pk = 1e-9;
	for (var i = 0; i < n; i++) pk = Math.max(pk, Math.abs(a.x[i]));
	b.write('RIFF', 0); b.writeUInt32LE(36 + n * 2, 4); b.write('WAVEfmt ', 8); b.writeUInt32LE(16, 16);
	b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22); b.writeUInt32LE(a.rate, 24); b.writeUInt32LE(a.rate * 2, 28);
	b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34); b.write('data', 36); b.writeUInt32LE(n * 2, 40);
	for (i = 0; i < n; i++) b.writeInt16LE(Math.round(a.x[i] / pk * 30000), 44 + i * 2);
	fs.writeFileSync(file, b);
}

function say(text, opts) {
	opts = opts || {};
	if (!GAINS && !opts.nofit) fitGains();
	var base = VOICES[opts.voice || 'paul'], mood = MOODS[opts.mood || 'plain'];
	var voice = { f0: base.f0 * mood.f0, range: base.range * mood.range, head: base.head, breath: base.breath + mood.breath };
	if (!opts.speed) opts.speed = mood.speed;
	var items = toPhonemes(text, opts.dict);
	var seq = toElements(items, opts.speed);
	var frames = toFrames(seq);
	var f0 = pitch(frames, voice);
	if (opts.mid) opts_mid = opts.mid;
	toAudio.idealVoice = opts.idealVoice; toAudio.idealNoise = opts.idealNoise;
	var r = render(frames, f0, voice, opts);
	if (opts.vgain) for (var i = 0; i < r.voiced.length; i++) r.voiced[i] *= opts.vgain;
	var audio = opts.cascade ? renderCascade(frames, f0, voice) : toAudio(r, opts.ideal, 62500, opts.out);
	if (audio.rate != Math.round(audio.rate)) audio.rate = 7813;
	return { items: items, seq: seq, frames: frames, f0: f0, audio: audio };
}
module.exports = { MOODS: MOODS, renderCascade: renderCascade, say: say, toPhonemes: toPhonemes, toElements: toElements, toFrames: toFrames, pitch: pitch, render: render, toAudio: toAudio, wav: wav, EL: EL, VOICES: VOICES };

if (require.main === module) {
	var a = process.argv.slice(2), o = {};
	a = a.filter(function (x) {
		if (x.indexOf('--voice=') == 0) { o.voice = x.slice(8); return false; }
		if (x.indexOf('--mood=') == 0) { o.mood = x.slice(7); return false; }
		if (x.indexOf('--out=') == 0) { o.out = x.slice(6); return false; }
		if (x.indexOf('--json=') == 0) { Object.assign(o, JSON.parse(x.slice(7))); return false; }
		if (x == '--ideal') { o.ideal = true; return false; }
		if (x == '--nodict') { o.dict = false; return false; }
		return true;
	});
	var r = say(a[0], o);
	wav(a[1] || 'say2.wav', r.audio);
	console.log(r.items.map(function (i) { return i.pause || i.ph.join(' '); }).join(' | '));
	console.log((r.frames.length / 100).toFixed(2) + ' s');
}
