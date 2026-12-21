// SPDX-License-Identifier: GPL-3.0-only
//
// Headless integration tests for the piano roll's score reader/writer.
// Run with tests/integration/run.sh; results are written into the score's
// "prtest" meta tag, which the script reads back from the saved file.
import QtQuick
import MuseScore 3.0
import "../PianoRoll/js/model.js" as Model
import "../PianoRoll/js/scoreReader.js" as Reader
import "../PianoRoll/js/scoreWriter.js" as Writer

MuseScore {
    title: "PianoRollTests"
    description: "Integration tests for the Piano Roll plugin"
    version: "1.0"
    requiresScore: true
    categoryCode: "composing-arranging-tools"
    thumbnailName: ""

    property string report: ""
    property int failures: 0

    function out(s) { report += s + "\n"; curScore.setMetaTag("prtest", report); }

    function env() {
        return {
            score: curScore,
            Element: Element,
            fraction: function (n, d) { return fraction(n, d); },
            cmd: function (name) { cmd(name); },
            removeElement: function (el) { removeElement(el); }
        };
    }

    function n(pitch, start, dur, voice, extra) {
        var o = { pitch: pitch, start: start, dur: dur, voice: voice || 0, velocity: 0, track: voice || 0 };
        if (extra) { for (var k in extra) { o[k] = extra[k]; } }
        return o;
    }

    function staffNotes(staff) { return Reader.readStaff(env(), staff || 0, { refs: false }).notes; }

    function fmt(list, withVoice) {
        return list.map(function (x) {
            return x.pitch + "@" + x.start + "+" + x.dur + (withVoice ? "v" + x.voice : "") + (x.velocity ? "!" + x.velocity : "");
        }).sort().join(" ");
    }

    function check(name, actual, expected) {
        if (actual === expected) {
            out("PASS " + name);
        } else {
            failures++;
            out("FAIL " + name + "\n   expected: " + expected + "\n   actual:   " + actual);
        }
    }

    // replace all notes of a staff with `after`
    function setStaff(staff, after) {
        var before = staffNotes(staff);
        var lo = 0, hi = 1;
        before.concat(after).forEach(function (x) { hi = Math.max(hi, x.start + x.dur); });
        after.forEach(function (x) { x.track = staff * 4 + (x.voice || 0); });
        return Writer.rewrite(env(), staff, before, after, lo, hi, "test");
    }

    function runCase(name, fn) {
        try { fn(); } catch (e) { failures++; out("FAIL " + name + " threw " + e + "\n" + (e.stack || "")); }
    }

    onRun: {
        out("MuseScore " + mscoreVersion);
        var Q = 480, H = 960, W = 1920;

        runCase("single quarter", function () {
            setStaff(0, [n(60, 0, Q)]);
            check("single quarter", fmt(staffNotes()), fmt([n(60, 0, Q)]));
        });

        runCase("chord and overlap", function () {
            setStaff(0, [n(60, 0, H), n(64, 0, H), n(67, Q, Q)]);
            check("chord and overlap", fmt(staffNotes(), true),
                  fmt([n(60, 0, H, 0), n(64, 0, H, 0), n(67, Q, Q, 1)], true));
        });

        runCase("barline tie", function () {
            setStaff(0, [n(62, 1440, H)]);
            check("barline tie", fmt(staffNotes()), fmt([n(62, 1440, H)]));
        });

        runCase("odd length 5/16", function () {
            setStaff(0, [n(65, 0, 600), n(67, 600, 360)]);
            check("odd length 5/16", fmt(staffNotes()), fmt([n(65, 0, 600), n(67, 600, 360)]));
        });

        runCase("triplets", function () {
            var t = [n(60, Q, 160), n(62, Q + 160, 160), n(64, Q + 320, 160), n(65, H, Q)];
            setStaff(0, t);
            check("triplets", fmt(staffNotes()), fmt(t));
        });

        runCase("triplet tied out of window", function () {
            var t = [n(60, 320, 640)];
            setStaff(0, t);
            check("triplet tied out of window", fmt(staffNotes()), fmt(t));
        });

        runCase("across time signature change", function () {
            // m4 starts at 3*W, m5 (3/4) at 4*W
            var t = [n(70, 4 * W - Q, Q + 1440 + Q)];
            setStaff(0, t);
            check("across time signature change", fmt(staffNotes()), fmt(t));
        });

        runCase("velocity fast path", function () {
            setStaff(0, [n(60, 0, 600)]);
            var before = staffNotes();
            Writer.setVelocities(env(), [{ note: before[0], velocity: 100 }]);
            check("velocity fast path", fmt(staffNotes()), fmt([n(60, 0, 600, 0, { velocity: 100 })]));
        });

        runCase("transpose fast path keeps tie chain", function () {
            setStaff(0, [n(60, 1440, H), n(64, 0, Q)]);
            var before = staffNotes();
            var target = before.filter(function (x) { return x.pitch === 60; })[0];
            Writer.transpose(env(), [{ note: target, delta: 3 }]);
            check("transpose fast path keeps tie chain", fmt(staffNotes()), fmt([n(63, 1440, H), n(64, 0, Q)]));
            Writer.transpose(env(), [{ note: staffNotes().filter(function (x) { return x.pitch === 63; })[0], delta: -14 }]);
            check("transpose down an octave+", fmt(staffNotes()), fmt([n(49, 1440, H), n(64, 0, Q)]));
        });

        runCase("delete fast path", function () {
            setStaff(0, [n(60, 0, H), n(64, 0, H), n(67, Q, Q, 1)]);
            var before = staffNotes();
            var del = before.filter(function (x) { return x.pitch === 67 || x.pitch === 64; });
            Writer.deleteNotes(env(), 0, del, Reader.readMeasures(curScore));
            check("delete fast path", fmt(staffNotes(), true), fmt([n(60, 0, H, 0)], true));
        });

        runCase("move keeps unrelated notes", function () {
            setStaff(0, [n(60, 0, Q), n(72, 2 * W, W)]);
            var before = staffNotes();
            var after = before.map(Model.cloneNote);
            after[0].start = Q; // move first note one beat later
            Writer.rewrite(env(), 0, before, after, 0, H, "move");
            check("move keeps unrelated notes", fmt(staffNotes()), fmt([n(60, Q, Q), n(72, 2 * W, W)]));
        });

        runCase("voice 2 cleared when emptied", function () {
            setStaff(0, [n(60, 0, W), n(64, 0, Q, 1)]);
            setStaff(0, [n(60, 0, W)]);
            check("voice 2 cleared when emptied", fmt(staffNotes(), true), fmt([n(60, 0, W, 0)], true));
        });

        runCase("bass staff", function () {
            var t = [n(36, 0, W), n(43, W, H)];
            setStaff(1, t);
            check("bass staff", fmt(staffNotes(1)), fmt(t.map(function (x) { var c = Model.cloneNote(x); c.track = 4; return c; })));
        });

        runCase("extends score at the end", function () {
            var measuresBefore = Reader.readMeasures(curScore).length;
            var last = Model.scoreEnd(Reader.readMeasures(curScore));
            setStaff(0, [n(60, last - Q, H)]);
            var measuresAfter = Reader.readMeasures(curScore).length;
            check("extends score at the end", fmt(staffNotes()) + " m+" + (measuresAfter - measuresBefore),
                  fmt([n(60, last - Q, H)]) + " m+1");
        });

        runCase("preview leaves score unchanged", function () {
            setStaff(0, [n(60, 0, Q)]);
            var fp = Model.fingerprint(staffNotes());
            Writer.preview(env(), 0, 67, 0);
            check("preview leaves score unchanged", Model.fingerprint(staffNotes()), fp);
        });

        // like the UI: add one note to what is there, unchanged notes locked
        function addLikeUi(nn) {
            var before = staffNotes();
            var after = before.map(function (x) { var c = Model.cloneNote(x); c.locked = true; return c; });
            after.push(nn);
            return Writer.rewrite(env(), 0, before, after, nn.start, nn.start + nn.dur, "add");
        }

        runCase("binary note into a triplet beat goes to voice 2", function () {
            var M5 = 4 * W;
            setStaff(0, [n(58, M5, 160), n(60, M5 + 160, 160), n(62, M5 + 320, 160)]);
            addLikeUi(n(64, M5 + 240, 240));
            check("binary note into a triplet beat goes to voice 2", fmt(staffNotes(), true),
                  fmt([n(58, M5, 160, 0), n(60, M5 + 160, 160, 0), n(62, M5 + 320, 160, 0), n(64, M5 + 240, 240, 1)], true));
        });

        runCase("voice 2 triplets next to voice 1 quarters", function () {
            setStaff(0, [n(72, 0, Q), n(72, Q, Q)]);
            addLikeUi(n(60, 0, 160));
            addLikeUi(n(62, 160, 160));
            check("voice 2 triplets next to voice 1 quarters", fmt(staffNotes(), true),
                  fmt([n(72, 0, Q, 0), n(72, Q, Q, 0), n(60, 0, 160, 1), n(62, 160, 160, 1)], true));
        });

        runCase("triplets in voice 2 against a binary voice 1", function () {
            var M5 = 4 * W;
            setStaff(0, [n(62, M5 + 120, Q)]);
            addLikeUi(n(58, M5, 160));
            check("tvb step 1", fmt(staffNotes(), true), fmt([n(62, M5 + 120, Q, 0), n(58, M5, 160, 1)], true));
            addLikeUi(n(60, M5 + 160, 160));
            check("tvb step 2", fmt(staffNotes(), true), fmt([n(62, M5 + 120, Q, 0), n(58, M5, 160, 1), n(60, M5 + 160, 160, 1)], true));
            addLikeUi(n(62, M5 + 320, 160));
            check("tvb step 3", fmt(staffNotes(), true), fmt([n(62, M5 + 120, Q, 0), n(58, M5, 160, 1), n(60, M5 + 160, 160, 1),
                                                               n(62, M5 + 320, 160, 1)], true));
            addLikeUi(n(64, M5 + 480, 480));
            check("tvb step 4", fmt(staffNotes(), true), fmt([n(62, M5 + 120, Q, 0), n(58, M5, 160, 1), n(60, M5 + 160, 160, 1),
                                                               n(62, M5 + 320, 160, 1), n(64, M5 + 480, 480, 1)], true));
        });

        runCase("preview over existing content leaves score unchanged", function () {
            var M5 = 4 * W;
            setStaff(0, [n(62, M5 + 120, Q), n(58, M5, 160, 1), n(60, M5 + 160, 160, 1), n(64, M5 + 480, 600, 1)]);
            var fp = fmt(staffNotes(), true);
            Writer.preview(env(), 0, 67, M5 + 200);
            check("preview over existing content leaves score unchanged", fmt(staffNotes(), true), fp);
        });

        runCase("same pitch overlapping in two voices", function () {
            var M5 = 4 * W;
            setStaff(0, [n(62, M5 + 120, Q)]);
            addLikeUi(n(60, M5, 160));
            addLikeUi(n(62, M5 + 160, 160));
            check("same pitch step 2", fmt(staffNotes(), true),
                  fmt([n(62, M5 + 120, Q, 0), n(60, M5, 160, 1), n(62, M5 + 160, 160, 1)], true));
            addLikeUi(n(64, M5 + 320, 160));
            check("same pitch step 3", fmt(staffNotes(), true),
                  fmt([n(62, M5 + 120, Q, 0), n(60, M5, 160, 1), n(62, M5 + 160, 160, 1), n(64, M5 + 320, 160, 1)], true));
        });

        runCase("same steps with previews in between", function () {
            var M5 = 4 * W;
            setStaff(0, [n(62, M5 + 120, Q)]);
            Writer.preview(env(), 0, 60, M5);
            addLikeUi(n(60, M5, 160));
            Writer.preview(env(), 0, 62, M5 + 160);
            addLikeUi(n(62, M5 + 160, 160));
            Writer.preview(env(), 0, 64, M5 + 320);
            addLikeUi(n(64, M5 + 320, 160));
            check("same steps with previews in between", fmt(staffNotes(), true),
                  fmt([n(62, M5 + 120, Q, 0), n(60, M5, 160, 1), n(62, M5 + 160, 160, 1), n(64, M5 + 320, 160, 1)], true));
        });

        runCase("move onto the triplet grid ties the pieces", function () {
            var M5 = 4 * W;
            setStaff(0, [n(62, M5 + 120, Q), n(60, M5, 160, 1)]);
            var before = staffNotes();
            var after = before.map(function (x) { var c = Model.cloneNote(x); c.locked = true; return c; });
            var d = after.filter(function (x) { return x.pitch === 62; })[0];
            d.start = M5 + 160; d.locked = false;
            Writer.rewrite(env(), 0, before, after, M5, M5 + 640, "move");
            check("move onto the triplet grid ties the pieces", fmt(staffNotes(), true),
                  fmt([n(62, M5 + 160, Q, 0), n(60, M5, 160, 1)], true));
        });

        runCase("triplet note across a barline is split and reported", function () {
            var res = setStaff(0, [n(60, W - 160, 320)]);
            check("triplet note across a barline is split and reported",
                  fmt(staffNotes()) + " broken=" + res.broken, fmt([n(60, W - 160, 160), n(60, W, 160)]) + " broken=1");
        });

        // ---- both staves of the piano in one roll
        function locked(list) { return list.map(function (x) { var c = Model.cloneNote(x); c.locked = true; return c; }); }
        function both() { return Reader.readStaves(env(), [0, 1], { refs: false }).notes; }
        function onStaff(list, staff) { return list.map(function (x) { var c = Model.cloneNote(x); c.track = staff * 4; return c; }); }

        runCase("both staves: adding to the lower staff keeps the upper", function () {
            setStaff(0, [n(72, 0, H, 0, { velocity: 90 })]);
            setStaff(1, [n(48, 0, W)]);
            var before = both();
            var add = n(52, W, Q); add.track = 4;
            Writer.rewrite(env(), [0, 1], before, locked(before).concat([add]), W, W + Q, "both");
            check("both staves: adding to the lower staff keeps the upper",
                  fmt(staffNotes(0)) + "|" + fmt(staffNotes(1)),
                  fmt([n(72, 0, H, 0, { velocity: 90 })]) + "|" + fmt(onStaff([n(48, 0, W), n(52, W, Q)], 1)));
        });

        runCase("both staves: move a note to the other staff in one edit", function () {
            setStaff(0, [n(72, 0, Q), n(60, Q, Q)]);
            setStaff(1, [n(48, 0, H)]);
            var before = both();
            var after = [];
            before.forEach(function (x) {
                var c = Model.cloneNote(x);
                if (x.pitch === 60) { c.track = 4; c.voice = 0; c.start = H; } else { c.locked = true; }
                after.push(c);
            });
            Writer.rewrite(env(), [0, 1], before, after, 0, W, "cross");
            check("both staves: move a note to the other staff in one edit",
                  fmt(staffNotes(0)) + "|" + fmt(staffNotes(1)),
                  fmt([n(72, 0, Q)]) + "|" + fmt(onStaff([n(48, 0, H), n(60, H, Q)], 1)));
        });

        runCase("both staves: selection keys from either staff", function () {
            setStaff(0, [n(72, 0, Q)]);
            setStaff(1, [n(48, 0, Q)]);
            var lo = Writer.findNote(env(), 4, 0, 48);
            curScore.selection.select(lo, false);
            var keys = Object.keys(Reader.selectedKeys(env(), [0, 1])).sort().join(",");
            curScore.selection.clear();
            check("both staves: selection keys from either staff", keys, "4:0:48");
        });

        // the reported case: a voice-2 note left alone after its voice-1
        // neighbour is deleted is moved back into voice 1
        runCase("set voice: lone voice-2 note into voice 1", function () {
            setStaff(0, []);
            setStaff(1, []);
            setStaff(0, [n(60, 0, Q), n(64, 0, H, 1)]);
            var before = staffNotes();
            var rest = before.filter(function (x) { return x.pitch !== 60; })
                             .map(function (x) { var c = Model.cloneNote(x); c.locked = true; return c; });
            Writer.rewrite(env(), 0, before, rest, 0, W, "delete");
            var mid = staffNotes();
            var keys = {};
            mid.forEach(function (x) { keys[x.key] = true; });
            var plan = Model.voiceChange(mid, keys, 0);
            Writer.rewrite(env(), 0, mid, plan.after, plan.from, plan.to, "voice 1");
            check("set voice: lone voice-2 note into voice 1",
                  fmt(mid, true) + " -> " + fmt(staffNotes(), true),
                  fmt([n(64, 0, H, 1)], true) + " -> " + fmt([n(64, 0, H, 0)], true));
        });

        runCase("set voice: a note that does not fit gives way", function () {
            setStaff(0, [n(60, 0, H), n(67, 0, Q, 1)]);
            var before = staffNotes();
            var keys = {};
            before.forEach(function (x) { if (x.pitch === 67) { keys[x.key] = true; } });
            var plan = Model.voiceChange(before, keys, 0);
            Writer.rewrite(env(), 0, before, plan.after, plan.from, plan.to, "voice 1");
            check("set voice: a note that does not fit gives way", fmt(staffNotes(), true),
                  fmt([n(60, 0, H, 0), n(67, 0, Q, 1)], true));
        });

        runCase("tempo markings are read with tick and speed", function () {
            setStaff(0, [n(60, 0, W), n(62, W, W)]);
            curScore.startCmd("tempo");
            var c = curScore.newCursor();
            c.track = 0;
            c.rewindToFraction(fraction(1, 1));     // bar 2
            var tt = newElement(Element.TEMPO_TEXT);
            tt.text = "♩ = 90";
            c.add(tt);
            tt.tempo = 1.5;                         // 90 quarters per minute
            curScore.endCmd();
            var got = Reader.readTempos(env()).filter(function (t) { return t.tick === W; });
            check("tempo markings are read with tick and speed",
                  got.map(function (t) { return t.tick + "@" + t.bps; }).join(","), W + "@1.5");
            curScore.startCmd("untempo");
            removeElement(tt);
            curScore.endCmd();
        });

        runCase("clear", function () {
            setStaff(0, []);
            setStaff(1, []);
            check("clear", fmt(staffNotes(0)) + "|" + fmt(staffNotes(1)), "|");
        });

        out(failures ? ("RESULT FAIL " + failures) : "RESULT OK");
    }
}
