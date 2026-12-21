// SPDX-License-Identifier: GPL-3.0-only
// Colors and small helpers shared by the piano roll components.
//
// All colors follow the host's own theme (ui.theme): light/dark/high
// contrast, the user's accent color and the UI fonts. When ui.theme is not
// available (headless runs, unit tests) a dark fallback palette is used.
//
// NOTE: files in this folder must not contain the host application's name,
// otherwise its plugin scanner lists them as separate plugins.
pragma Singleton
import QtQuick

QtObject {
    id: theme

    // ------------------------------------------------------------ host theme
    readonly property var host: (typeof ui !== "undefined" && ui && ui.theme) ? ui.theme : null

    readonly property bool isDark: host ? host.isDark : true
    readonly property color accent: host ? host.accentColor : "#2093fe"
    readonly property color bgPrimary: host ? host.backgroundPrimaryColor : "#2d2f31"
    readonly property color bgSecondary: host ? host.backgroundSecondaryColor : "#363638"
    readonly property color stroke: host ? host.strokeColor : "#1e1e1e"
    readonly property color text: host ? host.fontPrimaryColor : "#eaeaea"
    // fontSecondaryColor is meant for accent backgrounds (near white in the
    // light theme), so dim text is derived from the primary text color
    readonly property color textDim: mix(bgPrimary, text, 0.7)
    readonly property color button: host ? host.buttonColor : "#595959"
    readonly property real disabledOpacity: host ? host.itemOpacityDisabled : 0.3
    readonly property font bodyFont: host ? host.bodyFont : Qt.font({ pixelSize: 12 })
    readonly property string fontFamily: bodyFont.family
    readonly property int fontSize: bodyFont.pixelSize > 0 ? bodyFont.pixelSize : 12
    readonly property int smallFontSize: Math.max(9, fontSize - 2)

    // ------------------------------------------------------------- surfaces
    readonly property color panel: bgPrimary        // toolbar, ruler, side bars
    readonly property color bg: bgSecondary         // behind the grid and lanes
    readonly property color separator: stroke

    // grid rows and lines are tints of the background toward the text color,
    // so they read the same in light and dark themes
    function mix(a, b, t) {
        function c(v) { return Math.max(0, Math.min(1, v)); }
        return Qt.rgba(c(a.r + (b.r - a.r) * t), c(a.g + (b.g - a.g) * t), c(a.b + (b.b - a.b) * t), 1);
    }
    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }

    readonly property color rowWhite: mix(bgPrimary, text, isDark ? 0.02 : 0.0)
    readonly property color rowBlack: mix(bgPrimary, text, isDark ? -0.08 : 0.07)
    readonly property color rowC: mix(rowWhite, accent, 0.07)
    readonly property color lineSub: mix(bgPrimary, text, 0.06)
    readonly property color lineBeat: mix(bgPrimary, text, 0.13)
    readonly property color lineOctave: mix(bgPrimary, text, 0.22)
    readonly property color lineBar: mix(bgPrimary, text, 0.38)
    readonly property color outOfScore: alpha(isDark ? "#000000" : "#000000", isDark ? 0.28 : 0.08)

    // piano keys keep their real-world look, slightly toned down in dark mode
    readonly property color keyWhite: isDark ? "#dcdde0" : "#ffffff"
    readonly property color keyBlack: isDark ? "#1b1c1e" : "#2a2b2e"
    readonly property color keyLine: isDark ? "#8d9096" : "#b9bcc2"
    readonly property color keyLabel: "#55585e"
    readonly property color keyPressed: accent

    // voice colors (voices 1-4), same hues as the notation view
    readonly property var voiceColors: ["#2f7ae5", "#2f9a3a", "#d0661b", "#c1379c"]
    readonly property color selected: isDark ? "#ffffff" : "#111111"
    readonly property color ghost: accent
    readonly property color band: alpha(accent, 0.22)
    readonly property color playhead: accent

    // changes whenever anything a Canvas paints with changes
    readonly property string signature: [accent, bgPrimary, bgSecondary, text, textDim, stroke, isDark, fontFamily, fontSize].join("|")

    readonly property var pitchNames: ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    function isBlack(pitch) {
        var pc = ((pitch % 12) + 12) % 12;
        return pc === 1 || pc === 3 || pc === 6 || pc === 8 || pc === 10;
    }

    function pitchName(pitch) {
        return pitchNames[((pitch % 12) + 12) % 12] + (Math.floor(pitch / 12) - 1);
    }

    function canvasFont(px) { return px + "px \"" + fontFamily + "\""; }
}
