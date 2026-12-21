.pragma library
// SPDX-License-Identifier: GPL-3.0-only
//
// Pure logic of the piano roll: no MuseScore API calls in here, so the file
// can be unit tested with Node (see tests/unit).
//
// Units: everything is in MIDI ticks with MuseScore's division of 480 ticks
// per quarter note.
//
// A roll note:
//   { pitch, start, dur, voice (0-3), velocity (0 = automatic), track,
//     key (string identity derived from position) }

var DIV = 480;
var WHOLE = DIV * 4;
// The smallest binary grid step we write (1/64 note).
var BIN_STEP = 30;
// Width of a triplet window. A window that holds triplet positions is
// written as one 3:2 tuplet of length TRIPLET_WINDOW.
var TRIPLET_WINDOW = DIV;

function gcd(a, b) {
    a = Math.abs(a); b = Math.abs(b);
    while (b) { var t = a % b; a = b; b = t; }
    return a;
}

// Ticks -> reduced fraction of a whole note, e.g. 480 -> {num: 1, den: 4}.
function toFraction(ticks) {
    var g = gcd(ticks, WHOLE);
    return { num: ticks / g, den: WHOLE / g };
}

// Notatable binary durations with up to two dots, from a breve down to
// 1/128, sorted from long to short. Each entry: {ticks, base}.
var NOTATABLE = (function () {
    var out = [];
    var seen = {};
    function push(t, base) {
        if (!seen[t]) { seen[t] = true; out.push({ ticks: t, base: base }); }
    }
    for (var base = WHOLE * 2; base >= 15; base /= 2) {
        push(base, base);
        if (base >= 30) { push(base * 3 / 2, base); }
        if (base >= 60) { push(base * 7 / 4, base); }
    }
    out.sort(function (a, b) { return b.ticks - a.ticks; });
    return out;
})();

function isNotatable(ticks) {
    for (var i = 0; i < NOTATABLE.length; ++i) {
        if (NOTATABLE[i].ticks === ticks) { return true; }
    }
    return false;
}

// Splits `ticks` into notatable pieces. `offset` is the position of the
// first piece relative to the start of its metric unit (measure or tuplet);
// a piece may only start at a position that is a multiple of its undotted
// base value and may not cross the next-level boundary, which keeps rests
// and tied notes metrically readable.
function decompose(ticks, offset) {
    var out = [];
    var pos = offset || 0;
    var rest = ticks;
    var guard = 0;
    while (rest > 0) {
        if (++guard > 256) { throw new Error("decompose: no progress for " + ticks); }
        var picked = null;
        for (var i = 0; i < NOTATABLE.length; ++i) {
            var n = NOTATABLE[i];
            // start on a multiple of the base value and stay inside the
            // enclosing unit of twice the base (no dotted value straddling
            // a beat of the next level)
            if (n.ticks <= rest && pos % n.base === 0 && (pos % (2 * n.base)) + n.ticks <= 2 * n.base) {
                picked = n; break;
            }
        }
        if (!picked) {
            // Position is not aligned to anything notatable: take the
            // smallest value that fits so we can make progress.
            for (var j = NOTATABLE.length - 1; j >= 0; --j) {
                if (NOTATABLE[j].ticks <= rest) { picked = NOTATABLE[j]; break; }
            }
        }
        if (!picked) { throw new Error("decompose: " + ticks + " is not a multiple of 15 ticks"); }
        out.push(picked.ticks);
        pos += picked.ticks;
        rest -= picked.ticks;
    }
    return out;
}

// ---------------------------------------------------------------------------
// Measures

// measures: [{tick, ticks}] sorted by tick and contiguous.
function measureIndexAt(measures, tick) {
    var lo = 0, hi = measures.length - 1, ans = -1;
    while (lo <= hi) {
        var mid = (lo + hi) >> 1;
        if (measures[mid].tick <= tick) { ans = mid; lo = mid + 1; } else { hi = mid - 1; }
    }
    return ans;
}

function measureStartAtOrBefore(measures, tick) {
    var i = measureIndexAt(measures, tick);
    return i < 0 ? 0 : measures[i].tick;
}

function measureEndAtOrAfter(measures, tick) {
    var i = measureIndexAt(measures, tick);
    if (i < 0) { return measures.length ? measures[0].tick : tick; }
    var m = measures[i];
    if (m.tick === tick) { return tick; }
    return m.tick + m.ticks;
}

function scoreEnd(measures) {
    if (!measures.length) { return 0; }
    var last = measures[measures.length - 1];
    return last.tick + last.ticks;
}

// ---------------------------------------------------------------------------
// Snapping

function snap(tick, grid, mode) {
    if (!grid || grid <= 0) { return Math.round(tick); }
    var q = tick / grid;
    var r = mode === "floor" ? Math.floor(q) : (mode === "ceil" ? Math.ceil(q) : Math.round(q));
    return r * grid;
}

// Writing only supports binary positions (multiples of BIN_STEP) and
// triplet positions (multiples of 80, i.e. 1/16 triplets). Anything else is
// rounded to the closer of the two grids.
function quantizeTick(tick) {
    var b = Math.round(tick / BIN_STEP) * BIN_STEP;
    var t = Math.round(tick / 80) * 80;
    return Math.abs(b - tick) <= Math.abs(t - tick) ? b : t;
}

// ---------------------------------------------------------------------------
// Notes

function noteKey(n) {
    return n.track + ":" + n.start + ":" + n.pitch;
}

function noteEnd(n) { return n.start + n.dur; }

function overlaps(a, b) {
    return a.start < noteEnd(b) && b.start < noteEnd(a);
}

function cloneNote(n) {
    var c = {};
    for (var k in n) { if (Object.prototype.hasOwnProperty.call(n, k)) { c[k] = n[k]; } }
    return c;
}

// Fits `n` into a voice that already holds `list`? Notes in one voice may
// only overlap when they form a chord (same start and same duration) and
// they must not repeat a pitch.
function fitsVoice(list, n) {
    for (var i = 0; i < list.length; ++i) {
        var m = list[i];
        if (!overlaps(m, n)) { continue; }
        if (m.start !== n.start || m.dur !== n.dur) { return false; }
        if (m.pitch === n.pitch) { return false; }
    }
    return true;
}

// Assigns notes to voices 0..maxVoices-1.
//
// Notes flagged `locked` (unchanged notes already in the score) keep their
// voice whenever it still fits, so an edit never shuffles unrelated notes
// around. Other notes try their current voice first, then the lowest voice
// that fits. Notes that fit nowhere are returned in `overflow` and are not
// written.
function allocateVoices(notes, maxVoices) {
    maxVoices = maxVoices || 4;
    var voices = [];
    for (var v = 0; v < maxVoices; ++v) { voices.push([]); }
    var placed = [];
    var overflow = [];
    var pending = [];

    var sorted = notes.slice().sort(function (a, b) {
        return a.start - b.start || b.pitch - a.pitch;
    });

    for (var i = 0; i < sorted.length; ++i) {
        var n = sorted[i];
        if (n.locked && n.voice >= 0 && n.voice < maxVoices && fitsVoice(voices[n.voice], n)) {
            var c = cloneNote(n);
            voices[n.voice].push(c);
            placed.push(c);
        } else {
            pending.push(n);
        }
    }

    for (var j = 0; j < pending.length; ++j) {
        var p = pending[j];
        var order = [];
        if (p.voice >= 0 && p.voice < maxVoices) { order.push(p.voice); }
        for (var w = 0; w < maxVoices; ++w) { if (w !== p.voice) { order.push(w); } }
        var done = false;
        for (var k = 0; k < order.length; ++k) {
            if (fitsVoice(voices[order[k]], p)) {
                var cp = cloneNote(p);
                cp.voice = order[k];
                voices[order[k]].push(cp);
                placed.push(cp);
                done = true;
                break;
            }
        }
        if (!done) { overflow.push(p); }
    }

    placed.sort(function (a, b) { return a.start - b.start || a.voice - b.voice || a.pitch - b.pitch; });
    return { notes: placed, overflow: overflow };
}

// Smallest measure-aligned range [start, end) that contains [from, to) and
// does not cut through any of `notes`.
function dirtyRange(from, to, notes, measures) {
    var start = measureStartAtOrBefore(measures, from);
    var end = measureEndAtOrAfter(measures, Math.max(to, from + 1));
    var changed = true;
    var guard = 0;
    while (changed && guard++ < 1000) {
        changed = false;
        for (var i = 0; i < notes.length; ++i) {
            var n = notes[i];
            var e = noteEnd(n);
            if (n.start < start && e > start) {
                start = measureStartAtOrBefore(measures, n.start);
                changed = true;
            }
            if (n.start < end && e > end) {
                end = measureEndAtOrAfter(measures, e);
                changed = true;
            }
        }
    }
    var se = scoreEnd(measures);
    if (end > se) { end = se; }
    return { start: start, end: end };
}

// ---------------------------------------------------------------------------
// Write plan for one voice.
//
// The plugin API cannot add ties in a dependable way (MuseScore ignores the
// "tie" command while a plugin window has focus, and a Tie element cannot
// be added directly). So the plan is shaped such that MuseScore creates
// every tie itself: each chord is written once with a notatable length and
// then stretched to its full length (ChordRest.duration), which makes
// MuseScore split it into tied pieces - across barlines, and inside a
// tuplet as long as the chord fits into that tuplet.
//
// Returns {items, broken}. Items are executed in order by scoreWriter.js:
//   {type: "rest",  tick, ticks}
//       ticks is notatable and does not cross a barline.
//   {type: "chord", tick, ticks, first, notes: [{pitch, velocity}]}
//       first: notatable length of the first piece (inside its measure).
//   {type: "tuplet", tick, ticks, items: [...]}
//       a 3:2 tuplet of `ticks` actual length; inner items also carry
//       `nominal` (notated length = actual * 3/2). For inner chords `first`
//       is a nominal length too.
// broken: number of notes that had to be cut without a tie (a note on the
// triplet grid that crosses a barline).
//
// notes: notes of this voice (already allocated, no conflicting overlaps).

function isTripletBoundary(rel) {
    return rel % BIN_STEP !== 0;
}

// Returns the set of triplet windows (absolute start ticks): beats that
// contain a chord boundary which is not on the binary grid.
function tripletWindows(chords, measures) {
    var wins = {};
    function mark(t, isEnd) {
        var mi = measureIndexAt(measures, isEnd ? t - 1 : t);
        if (mi < 0) { return; }
        var rel = t - measures[mi].tick;
        if (!isTripletBoundary(rel)) { return; }
        var w = measures[mi].tick + Math.floor(rel / TRIPLET_WINDOW) * TRIPLET_WINDOW;
        wins[w] = true;
    }
    for (var i = 0; i < chords.length; ++i) {
        mark(chords[i].start, false);
        mark(chords[i].start + chords[i].dur, true);
    }
    return wins;
}

// A 3:2 tuplet of length L needs a notatable base length L/2.
function zoneLengthOk(len) {
    return len > 0 && len % 2 === 0 && isNotatable(len / 2);
}

// Tuplet zones: triplet windows, widened (by whole beats, inside their
// measure) until no chord crosses their edges and their length is usable.
// Returns [{start, end, mStart, mEnd, invalid}] sorted by start.
function tupletZones(chords, measures) {
    var wins = tripletWindows(chords, measures);
    var zones = [];
    for (var key in wins) {
        var w = parseInt(key, 10);
        var mi = measureIndexAt(measures, w);
        var m = measures[mi];
        zones.push({ start: w, end: Math.min(w + TRIPLET_WINDOW, m.tick + m.ticks),
                     mStart: m.tick, mEnd: m.tick + m.ticks, invalid: false });
    }
    zones.sort(function (a, b) { return a.start - b.start; });

    var changed = true;
    var guard = 0;
    while (changed && guard++ < 1000) {
        changed = false;
        // merge overlapping zones
        for (var i = 0; i + 1 < zones.length;) {
            if (zones[i + 1].start < zones[i].end) {
                zones[i].end = Math.max(zones[i].end, zones[i + 1].end);
                zones[i].invalid = zones[i].invalid || zones[i + 1].invalid;
                zones.splice(i + 1, 1);
                changed = true;
            } else {
                ++i;
            }
        }
        for (var z = 0; z < zones.length; ++z) {
            var zn = zones[z];
            if (zn.invalid) { continue; }
            for (var c = 0; c < chords.length; ++c) {
                var cs = chords[c].start, ce = chords[c].start + chords[c].dur;
                if (cs >= zn.end || ce <= zn.start) { continue; }
                if (cs < zn.start) {
                    var ns = Math.max(zn.mStart, zn.mStart + Math.floor((cs - zn.mStart) / TRIPLET_WINDOW) * TRIPLET_WINDOW);
                    if (ns < zn.start) { zn.start = ns; changed = true; }
                }
                if (ce > zn.end) {
                    var ne = Math.min(zn.mEnd, zn.mStart + Math.ceil((ce - zn.mStart) / TRIPLET_WINDOW) * TRIPLET_WINDOW);
                    if (ne > zn.end) { zn.end = ne; changed = true; }
                }
            }
            if (!zoneLengthOk(zn.end - zn.start)) {
                if (zn.end < zn.mEnd) {
                    zn.end = Math.min(zn.mEnd, zn.end + TRIPLET_WINDOW);
                } else if (zn.start > zn.mStart) {
                    zn.start = Math.max(zn.mStart, zn.start - TRIPLET_WINDOW);
                } else {
                    zn.invalid = true; // a whole measure that still does not fit
                }
                changed = true;
            }
        }
    }
    return zones;
}

function groupChords(notes) {
    var byStart = {};
    var list = [];
    for (var i = 0; i < notes.length; ++i) {
        var n = notes[i];
        var c = byStart[n.start];
        if (!c) {
            c = { start: n.start, dur: n.dur, notes: [] };
            byStart[n.start] = c;
            list.push(c);
        }
        c.notes.push({ pitch: n.pitch, velocity: n.velocity || 0 });
    }
    list.sort(function (a, b) { return a.start - b.start; });
    for (var j = 0; j < list.length; ++j) {
        list[j].notes.sort(function (a, b) { return a.pitch - b.pitch; });
    }
    return list;
}

function restItems(tick, ticks, offset) {
    var out = [];
    var parts = decompose(ticks, offset);
    var t = tick;
    for (var i = 0; i < parts.length; ++i) {
        out.push({ type: "rest", tick: t, ticks: parts[i] });
        t += parts[i];
    }
    return out;
}

// Walks [a, b): calls onChord(start, end, chord) for (clipped) chords and
// onGap(start, end) for the space between them.
function walkRegion(a, b, chords, onChord, onGap) {
    var t = a;
    for (var i = 0; i < chords.length; ++i) {
        var c = chords[i];
        var cs = Math.max(c.start, a), ce = Math.min(c.start + c.dur, b);
        if (ce <= cs) { continue; }
        if (cs > t) { onGap(t, cs); }
        onChord(cs, ce, c);
        t = ce;
    }
    if (t < b) { onGap(t, b); }
}

function buildVoicePlan(notes, rangeStart, rangeEnd, measures) {
    var chords = groupChords(notes.filter(function (n) {
        return n.start >= rangeStart && n.start < rangeEnd;
    }));
    var zones = tupletZones(chords, measures);

    // Positions inside zones that cannot be written as tuplets are moved to
    // the binary grid.
    var hasInvalid = zones.some(function (z) { return z.invalid; });
    if (hasInvalid) {
        chords.forEach(function (c) {
            var inBad = zones.some(function (z) { return z.invalid && c.start < z.end && c.start + c.dur > z.start; });
            if (!inBad) { return; }
            var s = Math.round(c.start / BIN_STEP) * BIN_STEP;
            var e = Math.max(s + BIN_STEP, Math.round((c.start + c.dur) / BIN_STEP) * BIN_STEP);
            c.start = s; c.dur = e - s;
        });
        zones = tupletZones(chords, measures);
    }
    zones = zones.filter(function (z) { return !z.invalid && z.end > rangeStart && z.start < rangeEnd; });

    var items = [];
    var broken = 0;
    function isCut(cs, ce, c) { return cs !== c.start || ce !== c.start + c.dur; }

    function binary(a, b) {
        walkRegion(a, b, chords, function (cs, ce, c) {
            if (isCut(cs, ce, c) && cs !== c.start) { broken++; }
            var mi = measureIndexAt(measures, cs);
            var mEnd = measures[mi].tick + measures[mi].ticks;
            var first = decompose(Math.min(ce, mEnd) - cs, cs - measures[mi].tick)[0];
            items.push({ type: "chord", tick: cs, ticks: ce - cs, first: first, notes: c.notes });
        }, function (gs, ge) {
            var sub = splitAtBarlines(gs, ge - gs, measures);
            for (var r = 0; r < sub.length; ++r) {
                var ri = restItems(sub[r].tick, sub[r].ticks, sub[r].tick - sub[r].measureTick);
                for (var k = 0; k < ri.length; ++k) { items.push(ri[k]); }
            }
        });
    }

    function tuplet(z) {
        var tp = { type: "tuplet", tick: z.start, ticks: z.end - z.start, items: [] };
        walkRegion(z.start, z.end, chords, function (cs, ce, c) {
            if (isCut(cs, ce, c) && cs !== c.start) { broken++; }
            var nominal = (ce - cs) * 3 / 2;
            var first = decompose(nominal, (cs - z.start) * 3 / 2)[0];
            tp.items.push({ type: "chord", tick: cs, ticks: ce - cs, nominal: nominal, first: first, notes: c.notes });
        }, function (gs, ge) {
            var parts = decompose((ge - gs) * 3 / 2, (gs - z.start) * 3 / 2);
            var t = gs;
            for (var k = 0; k < parts.length; ++k) {
                tp.items.push({ type: "rest", tick: t, ticks: parts[k] * 2 / 3, nominal: parts[k] });
                t += parts[k] * 2 / 3;
            }
        });
        items.push(tp);
    }

    var t = rangeStart;
    for (var i = 0; i < zones.length; ++i) {
        var z = zones[i];
        if (z.start > t) { binary(t, z.start); }
        tuplet(z);
        t = z.end;
    }
    if (t < rangeEnd) { binary(t, rangeEnd); }
    return { items: items, broken: broken };
}

function measureLen(measures, measureTick) {
    var i = measureIndexAt(measures, measureTick);
    return measures[i].ticks;
}

function splitAtBarlines(tick, ticks, measures) {
    var out = [];
    var t = tick;
    var end = tick + ticks;
    while (t < end) {
        var mi = measureIndexAt(measures, t);
        var m = measures[mi];
        var stop = Math.min(end, m.tick + m.ticks);
        out.push({ tick: t, ticks: stop - t, measureTick: m.tick });
        t = stop;
    }
    return out;
}

// ---------------------------------------------------------------------------
// Edits on the roll model. Each returns {notes, changed: [from, to]} where
// notes is the new full note list of the staff.

// Fingerprint of a note list, used to detect score changes while polling.
function fingerprint(notes) {
    var parts = [];
    for (var i = 0; i < notes.length; ++i) {
        var n = notes[i];
        parts.push(n.track + "/" + n.start + "/" + n.dur + "/" + n.pitch + "/" + (n.velocity || 0));
    }
    return parts.join(",");
}

// Classifies the difference between two versions of the same notes.
// before/after: arrays of notes matched by index (same note).
// Returns "pitch" when only pitches changed, "velocity" when only
// velocities changed, otherwise "structure".
function classifyChange(before, after) {
    if (before.length !== after.length) { return "structure"; }
    var pitch = false, vel = false;
    for (var i = 0; i < before.length; ++i) {
        var a = before[i], b = after[i];
        if (a.start !== b.start || a.dur !== b.dur) { return "structure"; }
        if (a.pitch !== b.pitch) { pitch = true; }
        if ((a.velocity || 0) !== (b.velocity || 0)) { vel = true; }
    }
    if (pitch && vel) { return "structure"; }
    if (pitch) { return "pitch"; }
    if (vel) { return "velocity"; }
    return "none";
}

// ---------------------------------------------------------------------------
// Several staves of one part (piano, organ, harp) in one roll.

// New notes at or above this pitch (middle C) go to the upper staff, lower
// ones to the staff below it.
var SPLIT_PITCH = 60;

function staffOfTrack(track) { return Math.floor(track / 4); }

// Staff a new note of `pitch` goes to. `staves` are the staff indices shown,
// top to bottom. Staves below the second one (e.g. organ pedals) are only
// reached by moving notes there explicitly.
function staffForPitch(pitch, staves) {
    if (!staves || !staves.length) { return 0; }
    if (staves.length === 1 || pitch >= SPLIT_PITCH) { return staves[0]; }
    return staves[1];
}

// Staves an edit changes: those of new or changed notes (not `locked`) in
// `after`, and those of notes in `before` that are gone from `after`.
// Returns sorted staff indices.
function changedStaves(before, after) {
    var kept = {};
    var out = {};
    for (var i = 0; i < after.length; ++i) {
        var a = after[i];
        if (a.locked) { kept[noteKey(a)] = true; } else { out[staffOfTrack(a.track)] = true; }
    }
    for (var j = 0; j < before.length; ++j) {
        if (!kept[noteKey(before[j])]) { out[staffOfTrack(before[j].track)] = true; }
    }
    return Object.keys(out).map(function (k) { return parseInt(k, 10); }).sort(function (x, y) { return x - y; });
}

// Notes of `list` that are on staff `staff`.
function notesOfStaff(list, staff) {
    return list.filter(function (n) { return staffOfTrack(n.track) === staff; });
}

// The "after" list for putting the notes with keys in `keys` into voice v
// (0-3) of their staff. Everything else is locked. The changed notes get v
// as their preferred voice but are not locked, so allocateVoices places
// them after the locked notes: if one does not fit in v (it overlaps a note
// of a different length there), it gives way instead of pushing a note the
// user did not touch out of its voice. Returns {after, from, to}, or null
// if nothing changes.
function voiceChange(notes, keys, v) {
    var after = [];
    var from = Infinity, to = 0;
    for (var i = 0; i < notes.length; ++i) {
        var c = cloneNote(notes[i]);
        delete c.ref;
        c.locked = true;
        if (keys[notes[i].key] && notes[i].voice !== v) {
            c.voice = v;
            c.track = staffOfTrack(notes[i].track) * 4 + v;
            c.locked = false;
            from = Math.min(from, c.start);
            to = Math.max(to, noteEnd(c));
        }
        after.push(c);
    }
    return to > 0 ? { after: after, from: from, to: to } : null;
}

// Used by Node tests; ignored by QML.
if (typeof module !== "undefined") {
    module.exports = {
        DIV: DIV, WHOLE: WHOLE, NOTATABLE: NOTATABLE,
        gcd: gcd, toFraction: toFraction, isNotatable: isNotatable, decompose: decompose,
        measureIndexAt: measureIndexAt, measureStartAtOrBefore: measureStartAtOrBefore,
        measureEndAtOrAfter: measureEndAtOrAfter, scoreEnd: scoreEnd,
        snap: snap, quantizeTick: quantizeTick,
        noteKey: noteKey, noteEnd: noteEnd, overlaps: overlaps, cloneNote: cloneNote,
        fitsVoice: fitsVoice, allocateVoices: allocateVoices, dirtyRange: dirtyRange,
        tripletWindows: tripletWindows, tupletZones: tupletZones, groupChords: groupChords,
        buildVoicePlan: buildVoicePlan, splitAtBarlines: splitAtBarlines,
        fingerprint: fingerprint, classifyChange: classifyChange,
        SPLIT_PITCH: SPLIT_PITCH, staffOfTrack: staffOfTrack, staffForPitch: staffForPitch,
        changedStaves: changedStaves, notesOfStaff: notesOfStaff, voiceChange: voiceChange
    };
}
