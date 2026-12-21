.pragma library
// SPDX-License-Identifier: GPL-3.0-only
//
// Score -> roll model. Reads notes of one staff through the MuseScore
// plugin API.
//
// `env` is built by PianoRoll.qml and gives this library access to the
// plugin context (a .pragma library file cannot see QML globals):
//   { score, Element, fraction(n, d) }

.import "model.js" as Model

function readMeasures(score) {
    var out = [];
    var m = score.firstMeasure;
    var guard = 0;
    while (m && guard++ < 100000) {
        out.push({ tick: m.tick.ticks, ticks: m.ticks.ticks });
        m = m.nextMeasure;
    }
    return out;
}

// [{tick, bps}] for every tempo marking (bps = quarter notes per second).
function readTempos(env) {
    var out = [];
    var m = env.score.firstMeasure;
    var guard = 0;
    while (m && guard++ < 100000) {
        var seg = m.firstSegment;
        while (seg) {
            var anns = seg.annotations;
            for (var i = 0; anns && i < anns.length; ++i) {
                var a = anns[i];
                if (a && a.type === env.Element.TEMPO_TEXT && a.tempo > 0) {
                    var t = seg.tick;
                    out.push({ tick: (t && typeof t === "object") ? t.ticks : t, bps: a.tempo });
                }
            }
            seg = seg.nextInMeasure;
        }
        m = m.nextMeasure;
    }
    return out;
}

// [{index, name, pitched, partName, partFirst, partCount, inPart}] for every
// staff of the score. partFirst is the index of the first staff of the
// staff's part, partCount the number of staves in the part, inPart the
// position of the staff in it.
function staffList(env) {
    var out = [];
    var staves = env.score.staves;
    var zero = env.fraction(0, 1);
    for (var i = 0; i < staves.length; ++i) {
        var st = staves[i];
        var part = st.part;
        var partName = part ? (part.longName || part.partName || ("Staff " + (i + 1))) : ("Staff " + (i + 1));
        var name = partName;
        var nInPart = part ? part.staves.length : 1;
        var k = 0;
        if (nInPart > 1) {
            for (var j = 0; j < nInPart; ++j) { if (part.staves[j].is(st)) { k = j; break; } }
            name += " (" + (k + 1) + ")";
        }
        var pitched = true;
        try { pitched = st.isPitchedStaff(zero) && !st.isDrumStaff(zero) && !st.isTabStaff(zero); } catch (e) { pitched = true; }
        out.push({ index: i, name: name, pitched: pitched, partName: partName, partFirst: i - k, partCount: nInPart, inPart: k });
    }
    return out;
}

function segmentTickOf(chord) {
    var seg = chord.parent;
    return seg ? seg.tick : 0;
}

// Reads all notes of `staffIdx`. Tied notes are merged into one roll note.
// Grace notes are skipped (the cursor only visits main chords).
//
// Returns {notes, measures}. Each note also carries the score `Note`
// wrapper of the first note of its tie chain in `ref` (valid until the
// score changes).
function readStaff(env, staffIdx, opts) {
    var score = env.score;
    var Element = env.Element;
    var withRefs = !opts || opts.refs !== false;
    var notes = [];
    for (var v = 0; v < 4; ++v) {
        var track = staffIdx * 4 + v;
        var c = score.newCursor();
        c.track = track;
        c.rewind(0);
        var guard = 0;
        while (c.segment && guard++ < 200000) {
            var el = c.element;
            if (el && el.type === Element.CHORD) {
                var tick = c.tick;
                var ns = el.notes;
                for (var i = 0; i < ns.length; ++i) {
                    var n = ns[i];
                    if (n.tieBack) { continue; } // continuation of a tie chain
                    var end;
                    var last = n.tieForward ? n.lastTiedNote : null;
                    if (last) {
                        var lc = last.parent;
                        end = segmentTickOf(lc) + lc.actualDuration.ticks;
                    } else {
                        end = tick + el.actualDuration.ticks;
                    }
                    var rn = {
                        pitch: n.pitch,
                        start: tick,
                        dur: Math.max(1, end - tick),
                        voice: v,
                        track: track,
                        velocity: n.userVelocity || 0,
                        tpc: n.tpc
                    };
                    rn.key = Model.noteKey(rn);
                    if (withRefs) { rn.ref = n; }
                    notes.push(rn);
                }
            }
            c.next();
        }
    }
    notes.sort(function (a, b) { return a.start - b.start || a.pitch - b.pitch || a.voice - b.voice; });
    return { notes: notes, measures: readMeasures(score) };
}

// Reads the notes of several staves (array of staff indices) into one list.
function readStaves(env, staves, opts) {
    var notes = [];
    var measures = [];
    for (var i = 0; i < staves.length; ++i) {
        var r = readStaff(env, staves[i], opts);
        notes = notes.concat(r.notes);
        measures = r.measures;
    }
    notes.sort(function (a, b) { return a.start - b.start || a.pitch - b.pitch || a.track - b.track; });
    return { notes: notes, measures: measures };
}

// Selected notes in the score as roll keys (first notes of tie chains).
// `staves` is a staff index or an array of them.
function selectedKeys(env, staves) {
    var want = {};
    [].concat(staves).forEach(function (s) { want[s] = true; });
    var out = {};
    var sel = env.score.selection;
    if (!sel) { return out; }
    var els = sel.elements;
    for (var i = 0; i < els.length && i < 500; ++i) {
        var e = els[i];
        if (!e || e.type !== env.Element.NOTE) { continue; }
        var n = e;
        if (n.tieBack) { n = n.firstTiedNote; }
        var chord = n.parent;
        if (!chord) { continue; }
        var track = chord.track;
        if (!want[Math.floor(track / 4)]) { continue; }
        out[track + ":" + segmentTickOf(chord) + ":" + n.pitch] = true;
    }
    return out;
}
