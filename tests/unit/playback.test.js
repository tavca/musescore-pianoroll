"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const P = require("./load")("js/playback.js");

const Q = 480, W = 1920;
const bars = (n, len = W) => Array.from({ length: n }, (_, i) => ({ tick: i * len, ticks: len }));
const near = (a, b, eps = 1e-6) => assert.ok(Math.abs(a - b) < eps, `${a} != ${b}`);

test("default tempo is 120 quarters per minute", () => {
    const map = P.tempoMap([]);
    near(P.tickToSec(map, W), 2);
    near(P.secToTick(map, 1), 2 * Q);
});

test("tempo changes are followed both ways", () => {
    // 120 bpm for one bar, then 60 bpm
    const map = P.tempoMap([{ tick: 0, bps: 2 }, { tick: W, bps: 1 }]);
    near(P.tickToSec(map, W), 2);
    near(P.tickToSec(map, W + Q), 3);
    for (const t of [0, 100, W - 1, W, W + 777, 3 * W]) near(P.secToTick(map, P.tickToSec(map, t)), t);
});

test("unsorted and duplicate tempo marks", () => {
    const map = P.tempoMap([{ tick: W, bps: 1 }, { tick: 0, bps: 4 }, { tick: 0, bps: 3 }]);
    near(P.tickToSec(map, W), 4 / 3);
});

test("beatSpan uses the reported number of beats", () => {
    const ms = [{ tick: 0, ticks: 1440 }, { tick: 1440, ticks: 1440 }]; // 6/8
    assert.deepEqual(JSON.parse(JSON.stringify(P.beatSpan(ms, 2, 2, 6))), { tick: 1440 + 240, ticks: 240 });
    assert.deepEqual(JSON.parse(JSON.stringify(P.beatSpan(ms, 1, 2, 0))), { tick: 480, ticks: 480 });
    assert.equal(P.beatSpan(ms, 3, 1, 4), null);
});

test("playTick follows the tempo map when measure and beat agree", () => {
    const map = P.tempoMap([]);
    const r = P.playTick(map, bars(4), 2.25, { measure: 2, beat: 1, beats: 4 }, null);
    near(r.tick, W + 240);
    assert.equal(r.anchor, null);
});

test("playTick snaps to the reported beat when the map disagrees (repeat)", () => {
    const map = P.tempoMap([]);
    // second time through bar 1 after a repeat: time says bar 3, host says bar 1 beat 2
    let r = P.playTick(map, bars(4), 4.5, { measure: 1, beat: 2, beats: 4 }, null);
    near(r.tick, Q);
    r = P.playTick(map, bars(4), 4.75, { measure: 1, beat: 2, beats: 4 }, r.anchor);
    near(r.tick, Q + 240);
    // never runs past the beat
    r = P.playTick(map, bars(4), 9, { measure: 1, beat: 2, beats: 4 }, r.anchor);
    assert.ok(r.tick < 2 * Q);
});

test("playTick without measure info uses the map", () => {
    near(P.playTick(P.tempoMap([]), bars(2), 1, null, null).tick, 2 * Q);
});

test("dateSeconds reads the time of day", () => {
    near(P.dateSeconds(new Date(Date.UTC(1971, 3, 1, 0, 1, 2, 500))), 62.5);
    assert.equal(P.dateSeconds(null), 0);
});
