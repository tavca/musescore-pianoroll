// SPDX-License-Identifier: GPL-3.0-only
// Keyboard shortcuts of the roll: the action list, default keys, naming a
// key event as a string ("Ctrl+Shift+Up") and the user's custom bindings.
// Pure (no QML globals), so it is unit tested.
.pragma library

// Each action has two slots (primary, secondary); "" is an empty slot.
var ACTIONS = [
    { id: "pitchUp",        label: "Transpose up a semitone",            keys: ["Up", ""] },
    { id: "pitchDown",      label: "Transpose down a semitone",          keys: ["Down", ""] },
    { id: "octaveUp",       label: "Transpose up an octave",             keys: ["Shift+Up", ""] },
    { id: "octaveDown",     label: "Transpose down an octave",           keys: ["Shift+Down", ""] },
    { id: "moveLeft",       label: "Move left one grid step",            keys: ["Left", ""] },
    { id: "moveRight",      label: "Move right one grid step",           keys: ["Right", ""] },
    { id: "shorten",        label: "Shorten by one grid step",           keys: ["Shift+Left", ""] },
    { id: "lengthen",       label: "Lengthen by one grid step",          keys: ["Shift+Right", ""] },
    { id: "shortenFine",    label: "Shorten by a 64th",                  keys: ["Shift+Alt+Left", ""] },
    { id: "lengthenFine",   label: "Lengthen by a 64th",                 keys: ["Shift+Alt+Right", ""] },
    { id: "dupUp",          label: "Duplicate a semitone up",            keys: ["Alt+Up", ""] },
    { id: "dupDown",        label: "Duplicate a semitone down",          keys: ["Alt+Down", ""] },
    { id: "dupOctaveUp",    label: "Duplicate an octave up",             keys: ["Shift+Alt+Up", ""] },
    { id: "dupOctaveDown",  label: "Duplicate an octave down",           keys: ["Shift+Alt+Down", ""] },
    { id: "staffUp",        label: "Move to the staff above",            keys: ["Ctrl+Shift+Up", ""] },
    { id: "staffDown",      label: "Move to the staff below",            keys: ["Ctrl+Shift+Down", ""] },
    { id: "voice1",         label: "Put in voice 1",                     keys: ["Ctrl+Alt+1", ""] },
    { id: "voice2",         label: "Put in voice 2",                     keys: ["Ctrl+Alt+2", ""] },
    { id: "voice3",         label: "Put in voice 3",                     keys: ["Ctrl+Alt+3", ""] },
    { id: "voice4",         label: "Put in voice 4",                     keys: ["Ctrl+Alt+4", ""] },
    { id: "deleteNotes",    label: "Delete notes",                       keys: ["Del", "Backspace"] },
    { id: "selectAll",      label: "Select all",                         keys: ["Ctrl+A", ""] },
    { id: "clearSelection", label: "Clear selection",                    keys: ["Esc", ""] },
    { id: "undo",           label: "Undo",                               keys: ["Ctrl+Z", ""] },
    { id: "redo",           label: "Redo",                               keys: ["Ctrl+Shift+Z", "Ctrl+Y"] }
];

// Qt key and modifier codes
var MOD_SHIFT = 0x02000000, MOD_CTRL = 0x04000000, MOD_ALT = 0x08000000, MOD_META = 0x10000000;
var NAMED = {
    0x01000000: "Esc", 0x01000001: "Tab", 0x01000003: "Backspace", 0x01000004: "Return",
    0x01000005: "Enter", 0x01000006: "Ins", 0x01000007: "Del", 0x01000010: "Home",
    0x01000011: "End", 0x01000012: "Left", 0x01000013: "Up", 0x01000014: "Right",
    0x01000015: "Down", 0x01000016: "PgUp", 0x01000017: "PgDown", 0x20: "Space"
};
// Shift, Control, Meta, Alt, CapsLock, NumLock, ScrollLock, AltGr, Backtab
var MODIFIER_KEYS = [0x01000020, 0x01000021, 0x01000022, 0x01000023, 0x01000024,
                     0x01000025, 0x01000026, 0x01001103, 0x01000002];

function keyName(key) {
    if (NAMED[key]) { return NAMED[key]; }
    if (key >= 0x01000030 && key <= 0x01000052) { return "F" + (key - 0x01000030 + 1); }
    if (key > 0x20 && key < 0x7f) { return String.fromCharCode(key).toUpperCase(); }
    if (key > 0x7f && key < 0x01000000) { return String.fromCharCode(key).toUpperCase(); }
    return "";
}

// "Ctrl+Shift+Alt+Meta+Key" for a key event, or "" for a lone modifier key
// (or a key without a name).
function sequence(key, modifiers) {
    if (MODIFIER_KEYS.indexOf(key) >= 0) { return ""; }
    var name = keyName(key);
    if (!name) { return ""; }
    var s = "";
    if (modifiers & MOD_CTRL) { s += "Ctrl+"; }
    if (modifiers & MOD_SHIFT) { s += "Shift+"; }
    if (modifiers & MOD_ALT) { s += "Alt+"; }
    if (modifiers & MOD_META) { s += "Meta+"; }
    return s + name;
}

function defaults() {
    var b = {};
    ACTIONS.forEach(function (a) { b[a.id] = a.keys.slice(); });
    return b;
}

// The bindings in effect: defaults, overridden per action by the stored
// JSON ({id: [primary, secondary]}, only actions the user changed).
function resolve(json) {
    var b = defaults();
    var saved = {};
    try { saved = json ? JSON.parse(json) : {}; } catch (e) { saved = {}; }
    for (var id in saved) {
        if (b[id] && saved[id] && saved[id].length === 2) {
            b[id] = [String(saved[id][0] || ""), String(saved[id][1] || "")];
        }
    }
    return b;
}

// What to store: only the actions that differ from the defaults.
function serialize(bindings) {
    var d = defaults();
    var out = {};
    for (var id in bindings) {
        if (d[id] && (bindings[id][0] !== d[id][0] || bindings[id][1] !== d[id][1])) {
            out[id] = bindings[id].slice();
        }
    }
    return JSON.stringify(out);
}

// {sequence: actionId}; the first action wins if a key is bound twice.
function buildMap(bindings) {
    var m = {};
    ACTIONS.forEach(function (a) {
        (bindings[a.id] || []).forEach(function (s) { if (s && !m[s]) { m[s] = a.id; } });
    });
    return m;
}

function copy(bindings) {
    var b = {};
    for (var id in bindings) { b[id] = bindings[id].slice(); }
    return b;
}

// Put seq into slot of action id ("" clears the slot). A key can only do one
// thing, so it is removed from wherever else it was bound.
// Returns {bindings, stolenFrom: [action ids it was removed from]}.
function assign(bindings, id, slot, seq) {
    var b = copy(bindings);
    var stolenFrom = [];
    if (seq) {
        for (var other in b) {
            for (var i = 0; i < 2; ++i) {
                if (b[other][i] === seq && !(other === id && i === slot)) {
                    b[other][i] = "";
                    if (other !== id) { stolenFrom.push(other); }
                }
            }
        }
    }
    b[id][slot] = seq;
    // keep the primary slot filled first
    if (!b[id][0] && b[id][1]) { b[id] = [b[id][1], ""]; }
    return { bindings: b, stolenFrom: stolenFrom };
}

// Back to the default keys of one action (taking them from other actions if
// they were reassigned). Same return value as assign().
function reset(bindings, id) {
    var d = defaults()[id];
    var b = copy(bindings);
    b[id] = ["", ""];
    var r1 = assign(b, id, 0, d[0]);
    var r2 = assign(r1.bindings, id, 1, d[1]);
    return { bindings: r2.bindings, stolenFrom: r1.stolenFrom.concat(r2.stolenFrom) };
}

function labelOf(id) {
    for (var i = 0; i < ACTIONS.length; ++i) { if (ACTIONS[i].id === id) { return ACTIONS[i].label; } }
    return id;
}

// "Ctrl+Shift+Z / Ctrl+Y" for tooltips
function text(bindings, id) {
    return (bindings[id] || []).filter(function (s) { return s; }).join(" / ");
}

// for the Node unit tests (QML has no "module")
if (typeof module !== "undefined") {
    module.exports = {
        ACTIONS: ACTIONS, sequence: sequence, keyName: keyName, defaults: defaults,
        resolve: resolve, serialize: serialize, buildMap: buildMap, assign: assign,
        reset: reset, labelOf: labelOf, text: text
    };
}
