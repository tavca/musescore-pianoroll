.pragma library
// SPDX-License-Identifier: GPL-3.0-only
//
// Roll -> score. Applies piano roll edits to the score through the plugin
// API. Every public function wraps its changes in one startCmd()/endCmd()
// pair, so each roll edit is a single undo step in MuseScore.
//
// `env` (built in PianoRoll.qml):
//   { score, Element, fraction(n, d), cmd(name), removeElement(el) }
//
// What we learned from MuseScore 4.7 (see README, "How it works"):
// - Cursor.addNote() overwrites whatever is at the cursor position and
//   advances it, so a range can be re-rendered without deleting first.
// - Setting ChordRest.duration to a non-notatable length (e.g. 5/16) makes
//   MuseScore split the chord into tied notatable pieces itself.
// - Cursor.setDuration() silently truncates non-notatable lengths, so we
//   only ever pass notatable values to it.
// - removeElement() on a rest in voice 2-4 turns it into a gap; MuseScore
//   drops a voice from a measure once only gaps are left.
// - Stretching a chord across barlines (or inside a tuplet it fits in)
//   makes MuseScore add the ties. This is the only way we create ties: the
//   "tie" command is ignored while a plugin window has focus (it is gated
//   on the notation page being the current UI context), and a Tie element
//   added through the API has no end note and crashes the undo code.
// - Commands that do work while the plugin window has focus include
//   pitch-up/pitch-down (they are gated differently).

.import "model.js" as Model
.import "scoreReader.js" as Reader

function frac(env, ticks) {
    var f = Model.toFraction(ticks);
    return env.fraction(f.num, f.den);
}

function cursorAt(env, track, tick) {
    var c = env.score.newCursor();
    c.track = track;
    c.rewindToFraction(frac(env, tick));
    return c;
}

function setDurationTicks(c, ticks) {
    var f = Model.toFraction(ticks);
    c.setDuration(f.num, f.den);
}

function chordAt(env, track, tick) {
    var c = cursorAt(env, track, tick);
    if (!c.segment || c.tick !== tick) { return null; }
    var el = c.element;
    return el && el.type === env.Element.CHORD ? el : null;
}

function findNote(env, track, tick, pitch) {
    var ch = chordAt(env, track, tick);
    if (!ch) { return null; }
    var ns = ch.notes;
    for (var i = 0; i < ns.length; ++i) {
        if (ns[i].pitch === pitch) { return ns[i]; }
    }
    return null;
}

// All notes of the tie chain that starts at `n`.
function tieChain(n) {
    var out = [];
    var guard = 0;
    while (n && guard++ < 1000) {
        out.push(n);
        var t = n.tieForward;
        n = t ? t.endNote : null;
    }
    return out;
}

// ---------------------------------------------------------------------------
// Fast paths (keep articulations, lyrics etc. attached to the chords)

// changes: [{note (roll note before), velocity}]
function setVelocities(env, changes) {
    env.score.startCmd("Piano Roll: velocity");
    for (var i = 0; i < changes.length; ++i) {
        var rn = changes[i].note;
        var n = findNote(env, rn.track, rn.start, rn.pitch);
        if (!n) { continue; }
        var chain = tieChain(n);
        for (var k = 0; k < chain.length; ++k) { chain[k].userVelocity = changes[i].velocity; }
    }
    env.score.endCmd();
}

// changes: [{note (roll note before), delta (semitones)}]
// Uses MuseScore's own pitch-up/down commands so that spelling (tpc) and
// transposing instruments are handled the same way as keyboard input.
function transpose(env, changes) {
    // group by delta so each group needs |delta| commands only
    var groups = {};
    for (var i = 0; i < changes.length; ++i) {
        var d = changes[i].delta;
        if (!d) { continue; }
        (groups[d] = groups[d] || []).push(changes[i].note);
    }
    env.score.startCmd("Piano Roll: transpose");
    var sel = env.score.selection;
    for (var key in groups) {
        var delta = parseInt(key, 10);
        var notes = [];
        for (var j = 0; j < groups[key].length; ++j) {
            var rn = groups[key][j];
            var n = findNote(env, rn.track, rn.start, rn.pitch);
            if (n) { notes.push(n); }
        }
        if (!notes.length) { continue; }
        sel.clear();
        for (var s = 0; s < notes.length; ++s) { sel.select(notes[s], s > 0); }
        var abs = Math.abs(delta);
        var octaves = Math.floor(abs / 12);
        var semis = abs % 12;
        for (var o = 0; o < octaves; ++o) { env.cmd(delta > 0 ? "pitch-up-octave" : "pitch-down-octave"); }
        for (var q = 0; q < semis; ++q) { env.cmd(delta > 0 ? "pitch-up" : "pitch-down"); }
    }
    sel.clear();
    env.score.endCmd();
}

// Deletes notes. A note that is the last one of its chord turns into a
// rest (MuseScore behaviour); in voices 2-4 such rests are removed again
// when their measure has no notes left in that voice.
function deleteNotes(env, staffIdx, rollNotes, measures) {
    env.score.startCmd("Piano Roll: delete");
    var touched = {};
    for (var i = 0; i < rollNotes.length; ++i) {
        var rn = rollNotes[i];
        var n = findNote(env, rn.track, rn.start, rn.pitch);
        if (!n) { continue; }
        var chain = tieChain(n);
        for (var k = chain.length - 1; k >= 0; --k) { env.removeElement(chain[k]); }
        if (rn.voice > 0) {
            var mi = Model.measureIndexAt(measures, rn.start);
            var mj = Model.measureIndexAt(measures, Model.noteEnd(rn) - 1);
            for (var m = mi; m <= mj && m >= 0; ++m) { touched[rn.track + ":" + m] = true; }
        }
    }
    for (var key in touched) {
        var parts = key.split(":");
        cleanupVoiceMeasure(env, parseInt(parts[0], 10), measures[parseInt(parts[1], 10)]);
    }
    env.score.endCmd();
}

// In voice 2-4: if the measure holds no chords in `track`, remove its rests.
function cleanupVoiceMeasure(env, track, measure) {
    if (!measure || track % 4 === 0) { return; }
    var end = measure.tick + measure.ticks;
    var rests = [];
    var guard = 0;
    // walk segments of the measure; c.next() moves within the track
    var sc = env.score.newCursor();
    sc.track = track;
    sc.rewindToFraction(frac(env, measure.tick));
    while (sc.segment && sc.tick < end && guard++ < 10000) {
        var el = sc.element;
        if (el) {
            if (el.type === env.Element.CHORD) { return; }
            if (el.type === env.Element.REST) { rests.push(el); }
        }
        sc.next();
    }
    for (var i = 0; i < rests.length; ++i) {
        try { env.removeElement(rests[i]); } catch (e) { /* already a gap */ }
    }
}

// ---------------------------------------------------------------------------
// Structural edits: re-render a measure range of one staff.

function ensureLength(env, measures, end) {
    var se = Model.scoreEnd(measures);
    if (end <= se || !measures.length) { return measures; }
    var lastLen = measures[measures.length - 1].ticks;
    var add = Math.ceil((end - se) / lastLen);
    env.score.appendMeasures(add);
    return Reader.readMeasures(env.score);
}

// Overwriting a range does not dissolve tuplets that are already there (new
// notes would end up inside them), so remove them first. MuseScore replaces
// a deleted tuplet with a rest.
function clearTuplets(env, track, range) {
    var found = [];
    var c = env.score.newCursor();
    c.track = track;
    c.rewindToFraction(frac(env, range.start));
    var guard = 0;
    while (c.segment && c.tick < range.end && guard++ < 100000) {
        var el = c.element;
        var tp = el ? el.tuplet : null;
        if (tp) {
            // outermost tuplet
            var g = 0;
            while (tp.tuplet && g++ < 16) { tp = tp.tuplet; }
            var dup = false;
            for (var i = 0; i < found.length; ++i) { if (found[i].is(tp)) { dup = true; break; } }
            if (!dup) { found.push(tp); }
        }
        c.next();
    }
    for (var k = 0; k < found.length; ++k) { env.removeElement(found[k]); }
    return found.length;
}

function writeChord(env, c, item, ticksForDuration) {
    var ns = item.notes;
    setDurationTicks(c, ticksForDuration);
    c.addNote(ns[0].pitch, false);
    for (var i = 1; i < ns.length; ++i) { c.addNote(ns[i].pitch, true); }
}

// Writes a chord with its first notatable piece, then stretches it to the
// full length (nominal length inside tuplets); MuseScore splits and ties.
function writeStretchedChord(env, track, item, full) {
    var c = cursorAt(env, track, item.tick);
    writeChord(env, c, item, item.first);
    if (full !== item.first) {
        var ch = chordAt(env, track, item.tick);
        if (ch) { ch.duration = frac(env, full); }
    }
}

function executePlan(env, track, plan, written) {
    for (var i = 0; i < plan.length; ++i) {
        var it = plan[i];
        var c;
        if (it.type === "rest") {
            c = cursorAt(env, track, it.tick);
            setDurationTicks(c, it.ticks);
            c.addRest();
        } else if (it.type === "chord") {
            writeStretchedChord(env, track, it, it.ticks);
            written.push(it);
        } else if (it.type === "tuplet") {
            c = cursorAt(env, track, it.tick);
            c.addTuplet(env.fraction(3, 2), frac(env, it.ticks));
            for (var j = 0; j < it.items.length; ++j) {
                var inner = it.items[j];
                if (inner.type === "rest") {
                    c = cursorAt(env, track, inner.tick);
                    setDurationTicks(c, inner.nominal);
                    c.addRest();
                } else {
                    writeStretchedChord(env, track, inner, inner.nominal);
                    written.push(inner);
                }
            }
        }
    }
}

// Applies velocities to the written chords (including the tied pieces
// MuseScore created when stretching them).
function finishChords(env, track, written) {
    for (var i = 0; i < written.length; ++i) {
        var it = written[i];
        var ch = chordAt(env, track, it.tick);
        if (!ch) { continue; }
        var ns = ch.notes;
        for (var k = 0; k < ns.length; ++k) {
            var want = 0;
            for (var q = 0; q < it.notes.length; ++q) {
                if (it.notes[q].pitch === ns[k].pitch) { want = it.notes[q].velocity || 0; }
            }
            if (!want) { continue; }
            var chain = tieChain(ns[k]);
            for (var z = 0; z < chain.length; ++z) { chain[z].userVelocity = want; }
        }
    }
}

// Re-renders the range [from, to) of one staff so that it holds `after`.
// Must run inside startCmd/endCmd. Returns {overflow, range, broken}.
function renderStaff(env, staffIdx, before, after, from, to, measures) {
    var alloc = Model.allocateVoices(after, 4);
    var range = Model.dirtyRange(from, to, before.concat(alloc.notes), measures);

    var broken = 0;
    var hadVoice = [false, false, false, false];
    for (var b = 0; b < before.length; ++b) {
        var bn = before[b];
        if (bn.start < range.end && Model.noteEnd(bn) > range.start) { hadVoice[bn.voice] = true; }
    }

    for (var v = 0; v < 4; ++v) {
        var vNotes = alloc.notes.filter(function (n) {
            return n.voice === v && n.start >= range.start && n.start < range.end;
        });
        if (v > 0 && !vNotes.length && !hadVoice[v]) { continue; }
        var track = staffIdx * 4 + v;
        var plan = Model.buildVoicePlan(vNotes, range.start, range.end, measures);
        broken += plan.broken;
        var written = [];
        clearTuplets(env, track, range);
        executePlan(env, track, plan.items, written);
        finishChords(env, track, written);
        if (v > 0) {
            var mi = Model.measureIndexAt(measures, range.start);
            for (var m = mi; m < measures.length && measures[m].tick < range.end; ++m) {
                cleanupVoiceMeasure(env, track, measures[m]);
            }
        }
    }
    return { overflow: alloc.overflow, range: range, broken: broken };
}

// Re-renders the score so that it holds `after` (the complete new note list
// of the staves shown). `before` is the list the edit started from;
// `from`/`to` bound the ticks the edit touched.
//
// `staves` is a staff index (that staff is re-rendered) or an array of the
// staff indices shown; then only the staves the edit changes are
// re-rendered (see Model.changedStaves), and a note moves to another staff
// by changing its track. All of it is one undo step.
//
// Returns {overflow: [notes not written], broken: number of notes written
// without their tie}.
function rewrite(env, staves, before, after, from, to, label) {
    var targets = (typeof staves === "number") ? [staves] : Model.changedStaves(before, after);
    var measures = Reader.readMeasures(env.score);
    var maxEnd = to;
    for (var i = 0; i < after.length; ++i) { maxEnd = Math.max(maxEnd, Model.noteEnd(after[i])); }

    env.score.startCmd(label || "Piano Roll: edit");
    measures = ensureLength(env, measures, maxEnd);
    var overflow = [];
    var broken = 0;
    for (var t = 0; t < targets.length; ++t) {
        var s = targets[t];
        var res = renderStaff(env, s, Model.notesOfStaff(before, s), Model.notesOfStaff(after, s), from, to, measures);
        overflow = overflow.concat(res.overflow);
        broken += res.broken;
    }
    env.score.endCmd();
    return { overflow: overflow, broken: broken };
}

// ---------------------------------------------------------------------------
// Audio preview.
//
// The plugin API has no "play this pitch" call, but MuseScore plays a note
// whenever it is moved with pitch-up/pitch-down (one of the few commands
// that also work while the plugin window has focus). So we write a
// temporary note one semitone off, move it onto the wanted pitch (which
// plays it), and roll the whole command back. The score and the undo stack
// end up unchanged.
function preview(env, staffIdx, pitch, tick) {
    var score = env.score;
    var measures = Reader.readMeasures(score);
    if (!measures.length) { return; }
    var t = Model.measureStartAtOrBefore(measures, Math.max(0, tick || 0));
    var from = pitch > 0 ? pitch - 1 : pitch + 1;
    score.startCmd("Piano Roll: preview");
    try {
        var c = cursorAt(env, staffIdx * 4, t);
        c.setDuration(1, 4);
        c.addNote(from, false);
        var n = findNote(env, staffIdx * 4, t, from);
        if (n) {
            score.selection.select(n, false);
            env.cmd(pitch > from ? "pitch-up" : "pitch-down");
        }
    } finally {
        // do not leave a selection pointing at the temporary note
        score.selection.clear();
        score.endCmd(true);
    }
}
