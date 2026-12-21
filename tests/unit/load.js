// Loads a QML JavaScript resource (".pragma library" / ".import" lines) into Node.
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");

module.exports = function load(rel) {
    const file = path.join(__dirname, "..", "..", "PianoRoll", rel);
    const src = fs.readFileSync(file, "utf8")
        .split("\n")
        .map((l) => (/^\s*\.(pragma|import)\b/.test(l) ? "" : l))
        .join("\n");
    const mod = { exports: {} };
    vm.runInNewContext(src, { module: mod, Math, Object, Error, JSON, Date }, { filename: file });
    return mod.exports;
};
