"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const M = require("./load")("js/model.js");

const Q = 480, H = 960, W = 1920, E = 240, S = 120;
const bars = (n, len = W) => Array.from({ length: n }, (_, i) => ({ tick: i * len, ticks: len }));
const note = (pitch, start, dur, voice = 0, extra = {}) =>
    Object.assign({ pitch, start, dur, voice, velocity: 0, track: voice }, extra);
// plain (JSON) copies so deepEqual is not confused by the vm realm
const plain = (x) => JSON.parse(JSON.stringify(x));

test("toFraction reduces", () => {
    assert.deepEqual(plain(M.toFraction(Q)), { num: 1, den: 4 });
    assert.deepEqual(plain(M.toFraction(600)), { num: 5, den: 16 });
    assert.deepEqual(plain(M.toFraction(W)), { num: 1, den: 1 });
});

test("notatable values", () => {
    for (const t of [W, H, Q, E, S, 60, 30, 15, 720, 1440, 360, 840]) assert.ok(M.isNotatable(t), String(t));
    for (const t of [600, 1200, 1680 + 1, 300]) assert.ok(!M.isNotatable(t), String(t));
});

test("decompose respects metric alignment", () => {
    assert.deepEqual(plain(M.decompose(W, 0)), [W]);
    assert.deepEqual(plain(M.decompose(600, 0)), [Q, S]);           // 5/16
    assert.deepEqual(plain(M.decompose(1440, 0)), [1440]);          // dotted half at bar start
    assert.deepEqual(plain(M.decompose(1440, Q)), [Q, H]);          // beats 2-4: quarter + half
    assert.deepEqual(plain(M.decompose(H + E, E)), [E, Q, Q]);      // off-beat span
    const sum = (a) => a.reduce((x, y) => x + y, 0);
    for (let off = 0; off < W; off += 30)
        for (let len = 30; off + len <= W; len += 30) {
            const parts = M.decompose(len, off);
            assert.equal(sum(parts), len);
            parts.forEach((p) => assert.ok(M.isNotatable(p)));
        }
});

test("measure helpers", () => {
    const ms = [{ tick: 0, ticks: 1440 }, { tick: 1440, ticks: W }, { tick: 3360, ticks: W }];
    assert.equal(M.measureIndexAt(ms, 0), 0);
    assert.equal(M.measureIndexAt(ms, 1439), 0);
    assert.equal(M.measureIndexAt(ms, 1440), 1);
    assert.equal(M.measureStartAtOrBefore(ms, 2000), 1440);
    assert.equal(M.measureEndAtOrAfter(ms, 2000), 3360);
    assert.equal(M.measureEndAtOrAfter(ms, 3360), 3360);
    assert.equal(M.scoreEnd(ms), 5280);
});

test("snap and quantize", () => {
    assert.equal(M.snap(250, E), E);
    assert.equal(M.snap(370, E), 480);
    assert.equal(M.snap(370, E, "floor"), E);
    assert.equal(M.quantizeTick(161), 160);
    assert.equal(M.quantizeTick(242), 240);
});

test("allocateVoices: chords stay together, overlaps go to voice 2", () => {
    const r = M.allocateVoices([note(60, 0, H), note(64, 0, H), note(67, Q, Q)]);
    assert.equal(r.overflow.length, 0);
    const v = Object.fromEntries(r.notes.map((n) => [n.pitch, n.voice]));
    assert.deepEqual(v, { 60: 0, 64: 0, 67: 1 });
});

test("allocateVoices: locked notes keep their voice", () => {
    const r = M.allocateVoices([note(72, 0, W, 1, { locked: true }), note(60, 0, Q, 0)]);
    const v = Object.fromEntries(r.notes.map((n) => [n.pitch, n.voice]));
    assert.deepEqual(v, { 72: 1, 60: 0 });
});

test("allocateVoices: duplicate pitch and >4 layers overflow", () => {
    const dup = M.allocateVoices([note(60, 0, Q), note(60, 0, H)]);
    assert.equal(dup.notes.length, 2); // same pitch, different lengths -> voice 2
    const many = [0, 1, 2, 3, 4].map((i) => note(60 + i, i * 30, W - i * 30));
    const r = M.allocateVoices(many);
    assert.equal(r.notes.length, 4);
    assert.equal(r.overflow.length, 1);
});

test("dirtyRange widens to measures and covers crossing notes", () => {
    const ms = bars(4);
    assert.deepEqual(plain(M.dirtyRange(500, 600, [], ms)), { start: 0, end: W });
    const long = [note(60, W - Q, H)]; // crosses bar 1 -> 2
    assert.deepEqual(plain(M.dirtyRange(W + 10, W + 20, long, ms)), { start: 0, end: 2 * W });
});

const planOf = (...a) => plain(M.buildVoicePlan(...a));
const flat = (items) => items.flatMap((i) => (i.type === "tuplet" ? i.items : [i]));

test("buildVoicePlan: rests fill gaps, chords are grouped", () => {
    const { items, broken } = planOf([note(60, Q, Q), note(64, Q, Q)], 0, W, bars(1));
    assert.equal(broken, 0);
    assert.deepEqual(items.map((i) => [i.type, i.tick, i.ticks]), [["rest", 0, Q], ["chord", Q, Q], ["rest", H, H]]);
    assert.deepEqual(items[1].notes.map((n) => n.pitch), [60, 64]);
    assert.equal(items[1].first, Q);
});

test("buildVoicePlan: a note across a barline is one stretched chord", () => {
    const { items } = planOf([note(60, 1440, H)], 0, 2 * W, bars(2));
    const chords = items.filter((i) => i.type === "chord");
    assert.deepEqual(chords.map((c) => [c.tick, c.ticks, c.first]), [[1440, H, Q]]);
});

test("buildVoicePlan: odd length uses first notatable piece", () => {
    const { items } = planOf([note(60, 0, 600)], 0, W, bars(1));
    assert.equal(items[0].first, Q);
    assert.equal(items[0].ticks, 600);
    assert.equal(items.reduce((s, i) => s + i.ticks, 0), W);
});

test("buildVoicePlan: triplets become a 3:2 tuplet of one beat", () => {
    const { items } = planOf([note(60, 0, 160), note(62, 160, 160), note(64, 320, 160)], 0, W, bars(1));
    assert.deepEqual([items[0].type, items[0].tick, items[0].ticks], ["tuplet", 0, Q]);
    assert.deepEqual(items[0].items.map((i) => [i.type, i.tick, i.ticks, i.nominal, i.first]), [
        ["chord", 0, 160, 240, 240], ["chord", 160, 160, 240, 240], ["chord", 320, 160, 240, 240]]);
    assert.deepEqual(items.slice(1).map((i) => [i.type, i.tick, i.ticks]), [["rest", Q, Q], ["rest", H, H]]);
});

test("buildVoicePlan: a tuplet grows to contain a note leaving it", () => {
    const { items, broken } = planOf([note(60, 320, 640)], 0, W, bars(1));
    assert.equal(broken, 0);
    assert.deepEqual([items[0].type, items[0].tick, items[0].ticks], ["tuplet", 0, H]);
    assert.deepEqual(items[0].items.map((i) => [i.type, i.tick, i.ticks, i.nominal, i.first || 0]), [
        ["rest", 0, 320, 480, 0], ["chord", 320, 640, 960, 480]]);
    assert.deepEqual(items.slice(1).map((i) => [i.type, i.tick, i.ticks]), [["rest", H, H]]);
});

test("buildVoicePlan: a binary note running into triplets joins the tuplet", () => {
    const { items } = planOf([note(60, 240, 480), note(62, 720, 160), note(64, 880, 80)], 0, W, bars(1));
    assert.deepEqual([items[0].type, items[0].tick, items[0].ticks], ["tuplet", 0, H]);
    assert.ok(items[0].items.some((i) => i.type === "chord" && i.tick === 240 && i.nominal === 720));
});

test("buildVoicePlan: tuplet length is fixed up to a valid base (3/4 bar)", () => {
    const ms = [{ tick: 0, ticks: 1440 }];
    // a note from beat 1 to the middle of beat 3 on the triplet grid -> zone of 3 beats
    const { items } = planOf([note(60, 0, 1120)], 0, 1440, ms);
    assert.deepEqual([items[0].type, items[0].tick, items[0].ticks], ["tuplet", 0, 1440]);
});

test("buildVoicePlan: a triplet note across a barline is reported as broken", () => {
    const { items, broken } = planOf([note(60, W - 160, 320)], 0, 2 * W, bars(2));
    assert.equal(broken, 1);
    const pieces = flat(items).filter((i) => i.type === "chord");
    assert.deepEqual(pieces.map((p) => [p.tick, p.ticks]), [[W - 160, 160], [W, 160]]);
});

test("buildVoicePlan covers the range exactly for many random voices", () => {
    const ms = [{ tick: 0, ticks: 1440 }, { tick: 1440, ticks: W }, { tick: 3360, ticks: 1440 }];
    let seed = 7;
    const rnd = (n) => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed % n; };
    for (let iter = 0; iter < 400; ++iter) {
        const ns = [];
        let t = 0;
        while (t < 4800) {
            const grid = rnd(2) ? 120 : 160;
            const gap = rnd(3) * grid, len = (1 + rnd(8)) * grid;
            const start = Math.ceil((t + gap) / grid) * grid;
            if (start + len > 4800) break;
            ns.push(note(60 + rnd(12), start, len)); t = start + len;
        }
        const { items } = planOf(ns, 0, 4800, ms);
        let pos = 0;
        const chordCover = {};
        flat(items).forEach((i) => {
            assert.equal(i.tick, pos, "contiguous at " + pos);
            if (i.nominal) {
                assert.equal(i.nominal, i.ticks * 3 / 2);
                if (i.type === "rest") assert.ok(M.isNotatable(i.nominal), "nominal rest " + i.nominal);
                else assert.ok(M.isNotatable(i.first) && i.first <= i.nominal, "nominal first " + i.first);
            } else if (i.type === "rest") assert.ok(M.isNotatable(i.ticks), "rest " + i.ticks);
            else assert.ok(M.isNotatable(i.first) && i.first <= i.ticks, "first " + i.first);
            if (i.type === "chord") chordCover[i.notes[0].pitch + "@" + i.tick] = i.ticks;
            pos += i.ticks;
        });
        assert.equal(pos, 4800);
        items.filter((i) => i.type === "tuplet").forEach((tp) => {
            assert.equal(tp.items.reduce((s, x) => s + x.ticks, 0), tp.ticks);
            assert.ok(M.isNotatable(tp.ticks / 2), "tuplet base " + tp.ticks);
            const mi = M.measureIndexAt(ms, tp.tick);
            assert.ok(tp.tick + tp.ticks <= ms[mi].tick + ms[mi].ticks, "tuplet inside measure");
        });
        // every note is written in one piece unless it crosses a barline on the triplet grid
        ns.forEach((n) => {
            const whole = chordCover[n.pitch + "@" + n.start] === n.dur;
            const mi = M.measureIndexAt(ms, n.start);
            const crosses = n.start + n.dur > ms[mi].tick + ms[mi].ticks;
            assert.ok(whole || crosses, "note " + n.start + "+" + n.dur + " split");
        });
    }
});

test("classifyChange", () => {
    const a = [note(60, 0, Q)];
    assert.equal(M.classifyChange(a, [note(62, 0, Q)]), "pitch");
    assert.equal(M.classifyChange(a, [note(60, 0, Q, 0, { velocity: 90 })]), "velocity");
    assert.equal(M.classifyChange(a, [note(60, E, Q)]), "structure");
    assert.equal(M.classifyChange(a, a), "none");
});

test("staffForPitch splits at middle C", () => {
    assert.equal(M.staffForPitch(60, [0, 1]), 0);
    assert.equal(M.staffForPitch(59, [0, 1]), 1);
    assert.equal(M.staffForPitch(40, [2, 3, 4]), 3);   // third staff only by explicit moves
    assert.equal(M.staffForPitch(40, [5]), 5);
});

test("changedStaves finds the staves an edit touches", () => {
    const rh = note(72, 0, Q, 0, { track: 0 });
    const lh = note(48, 0, Q, 0, { track: 4 });
    const locked = (n) => Object.assign({}, n, { locked: true });
    // new note on the lower staff only
    assert.deepEqual(plain(M.changedStaves([rh, lh], [locked(rh), locked(lh), note(50, Q, Q, 0, { track: 4 })])), [1]);
    // moving a note from the upper to the lower staff touches both
    const moved = Object.assign({}, rh, { track: 4, pitch: 55 });
    assert.deepEqual(plain(M.changedStaves([rh, lh], [locked(lh), moved])), [0, 1]);
    // deleting from the upper staff
    assert.deepEqual(plain(M.changedStaves([rh, lh], [locked(lh)])), [0]);
});

test("voiceChange moves a lone voice-2 note into voice 1", () => {
    const v2 = note(64, Q, Q, 1, { track: 1, key: "1:480:64" });
    const plan = M.voiceChange([v2], { "1:480:64": true }, 0);
    assert.deepEqual(plain(plan.after.map((x) => [x.voice, x.track, x.locked])), [[0, 0, false]]);
    assert.equal(plan.from, Q);
    assert.equal(plan.to, H);
    const alloc = M.allocateVoices(plan.after, 4);
    assert.equal(alloc.notes[0].voice, 0);
    assert.deepEqual(plain(M.changedStaves([v2], plan.after)), [0]);
});

test("voiceChange keeps the staff and locks the other notes", () => {
    const a = note(48, 0, H, 0, { track: 4, key: "4:0:48" });
    const b = note(52, 0, Q, 1, { track: 5, key: "5:0:52" });
    const plan = M.voiceChange([a, b], { "5:0:52": true }, 2);
    assert.deepEqual(plain(plan.after.map((x) => [x.pitch, x.voice, x.track, x.locked])),
                     [[48, 0, 4, true], [52, 2, 6, false]]);
});

test("voiceChange: nothing to do when already in that voice", () => {
    const a = note(60, 0, Q, 0, { track: 0, key: "0:0:60" });
    assert.equal(M.voiceChange([a], { "0:0:60": true }, 0), null);
});

test("voiceChange: a note that overlaps a different length stays out of that voice", () => {
    const long = note(60, 0, H, 0, { track: 0, key: "0:0:60" });
    const short = note(67, 0, Q, 1, { track: 1, key: "1:0:67" });
    const plan = M.voiceChange([long, short], { "1:0:67": true }, 0);
    const alloc = M.allocateVoices(plan.after, 4);
    const placed = alloc.notes.find((x) => x.pitch === 67);
    assert.notEqual(placed.voice, 0);
    assert.equal(alloc.notes.find((x) => x.pitch === 60).voice, 0);
});
