"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const S = require("./load")("js/shortcuts.js");

const plain = (x) => JSON.parse(JSON.stringify(x));
const SHIFT = 0x02000000, CTRL = 0x04000000, ALT = 0x08000000, KEYPAD = 0x20000000;
const KEY = { Up: 0x01000013, Left: 0x01000012, Delete: 0x01000007, Shift: 0x01000020, A: 0x41, Z: 0x5a, F5: 0x01000034 };

test("sequence names keys and modifiers in a fixed order", () => {
    assert.equal(S.sequence(KEY.Up, 0), "Up");
    assert.equal(S.sequence(KEY.Up, ALT | SHIFT | CTRL), "Ctrl+Shift+Alt+Up");
    assert.equal(S.sequence(KEY.Z, CTRL), "Ctrl+Z");
    assert.equal(S.sequence(0x61, 0), "A");
    assert.equal(S.sequence(KEY.Delete, 0), "Del");
    assert.equal(S.sequence(KEY.F5, 0), "F5");
    assert.equal(S.sequence(KEY.Up, KEYPAD), "Up", "keypad flag is ignored");
});

test("a lone modifier key is not a shortcut", () => {
    assert.equal(S.sequence(KEY.Shift, SHIFT), "");
});

test("every default key maps to its action", () => {
    const map = S.buildMap(S.defaults());
    for (const a of S.ACTIONS) {
        for (const k of a.keys) if (k) assert.equal(map[k], a.id, k);
    }
    assert.equal(map[S.sequence(KEY.Z, CTRL | SHIFT)], "redo");
});

test("default keys are unique", () => {
    const seen = {};
    for (const a of S.ACTIONS) for (const k of a.keys) if (k) {
        assert.ok(!seen[k], k + " bound twice");
        seen[k] = true;
    }
});

test("assign moves a key away from the action that had it", () => {
    const r = S.assign(S.defaults(), "undo", 0, "Up");
    assert.deepEqual(plain(r.bindings.undo), ["Up", ""]);
    assert.deepEqual(plain(r.bindings.pitchUp), ["", ""]);
    assert.deepEqual(plain(r.stolenFrom), ["pitchUp"]);
    assert.equal(S.buildMap(r.bindings)["Up"], "undo");
    assert.equal(S.buildMap(r.bindings)["Ctrl+Z"], undefined);
});

test("clearing the primary slot moves the secondary up", () => {
    const b = S.assign(S.defaults(), "redo", 0, "").bindings;
    assert.deepEqual(plain(b.redo), ["Ctrl+Y", ""]);
});

test("serialize stores only changes, resolve restores them", () => {
    assert.equal(S.serialize(S.defaults()), "{}");
    const b = S.assign(S.defaults(), "dupUp", 0, "Ctrl+Alt+Up").bindings;
    const json = S.serialize(b);
    assert.deepEqual(JSON.parse(json), { dupUp: ["Ctrl+Alt+Up", ""] });
    assert.deepEqual(plain(S.resolve(json)), plain(b));
});

test("resolve survives bad or outdated data", () => {
    assert.deepEqual(plain(S.resolve("not json")), plain(S.defaults()));
    assert.deepEqual(plain(S.resolve('{"gone": ["X", ""], "undo": "bad"}')), plain(S.defaults()));
});

test("reset restores the defaults and takes the keys back", () => {
    let b = S.assign(S.defaults(), "undo", 0, "F5").bindings;
    b = S.assign(b, "selectAll", 0, "Ctrl+Z").bindings;
    const r = S.reset(b, "undo");
    assert.deepEqual(plain(r.bindings.undo), ["Ctrl+Z", ""]);
    assert.deepEqual(plain(r.bindings.selectAll), ["", ""]);
    assert.deepEqual(plain(r.stolenFrom), ["selectAll"]);
});

test("text joins the slots for tooltips", () => {
    assert.equal(S.text(S.defaults(), "redo"), "Ctrl+Shift+Z / Ctrl+Y");
    assert.equal(S.text(S.defaults(), "undo"), "Ctrl+Z");
});
