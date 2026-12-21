// SPDX-License-Identifier: GPL-3.0-only
// Playback position: converts between playback time (seconds) and score
// ticks. The host only reports the time, plus the measure and beat it is
// in; there is no tick. Pure (no QML globals), so it is unit tested.
.pragma library

var DIV = 480;              // ticks per quarter note
var DEFAULT_BPS = 2;        // 120 quarter notes per minute

// tempos: [{tick, bps}] (quarter notes per second, from tempo markings).
// Returns [{tick, sec, bps}] sorted by tick, starting at tick 0.
function tempoMap(tempos) {
    var list = (tempos || []).filter(function (t) { return t.bps > 0 && t.tick >= 0; })
                             .slice().sort(function (a, b) { return a.tick - b.tick; });
    var map = [{ tick: 0, sec: 0, bps: DEFAULT_BPS }];
    for (var i = 0; i < list.length; ++i) {
        var last = map[map.length - 1];
        if (list[i].tick === last.tick) { last.bps = list[i].bps; continue; }
        map.push({ tick: list[i].tick, sec: last.sec + (list[i].tick - last.tick) / DIV / last.bps, bps: list[i].bps });
    }
    return map;
}

function segmentAtTick(map, tick) {
    var s = map[0];
    for (var i = 1; i < map.length && map[i].tick <= tick; ++i) { s = map[i]; }
    return s;
}

function tickToSec(map, tick) {
    var s = segmentAtTick(map, tick);
    return s.sec + (tick - s.tick) / DIV / s.bps;
}

function secToTick(map, sec) {
    var s = map[0];
    for (var i = 1; i < map.length && map[i].sec <= sec; ++i) { s = map[i]; }
    return s.tick + (sec - s.sec) * s.bps * DIV;
}

// Start tick and length of beat `beat` (1-based) of measure `measure`
// (1-based) with `beats` beats, or null if the measure does not exist.
function beatSpan(measures, measure, beat, beats) {
    var m = measures[measure - 1];
    if (!m) { return null; }
    var n = beats > 0 ? beats : Math.max(1, Math.round(m.ticks / DIV));
    var len = m.ticks / n;
    var b = Math.max(1, Math.min(n, beat || 1));
    return { tick: m.tick + (b - 1) * len, ticks: len };
}

// The tick being played.
//   sec      playback time
//   info     {measure, beat, beats} as the host reports them (may be null)
//   anchor   the result's anchor from the previous call (or null)
// Returns {tick, anchor}.
//
// The tempo map gives the tick directly. The host's measure and beat win
// when they disagree (repeats, or tempo changes the map does not know):
// then the position is the start of that beat plus the time since the beat
// was first seen, at the local tempo.
function playTick(map, measures, sec, info, anchor) {
    var t = secToTick(map, Math.max(0, sec));
    var span = info ? beatSpan(measures, info.measure, info.beat, info.beats) : null;
    if (!span) { return { tick: t, anchor: null }; }
    if (t >= span.tick - 1 && t < span.tick + span.ticks) { return { tick: Math.max(t, span.tick), anchor: null }; }
    if (!anchor || anchor.tick !== span.tick || sec < anchor.sec) { anchor = { tick: span.tick, sec: sec }; }
    var off = (sec - anchor.sec) * segmentAtTick(map, span.tick).bps * DIV;
    return { tick: span.tick + Math.max(0, Math.min(span.ticks - 1, off)), anchor: anchor };
}

// Seconds from a time value the host gives as a date (playTime,
// maxPlayTime): only the time of day counts.
function dateSeconds(d) {
    if (!d || typeof d.getUTCHours !== "function") { return 0; }
    return d.getUTCHours() * 3600 + d.getUTCMinutes() * 60 + d.getUTCSeconds() + d.getUTCMilliseconds() / 1000;
}

// for the Node unit tests (QML has no "module")
if (typeof module !== "undefined") {
    module.exports = {
        DIV: DIV, DEFAULT_BPS: DEFAULT_BPS, tempoMap: tempoMap, tickToSec: tickToSec,
        secToTick: secToTick, beatSpan: beatSpan, playTick: playTick, dateSeconds: dateSeconds
    };
}
