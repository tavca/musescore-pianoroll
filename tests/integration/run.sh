#!/usr/bin/env bash
# Runs the integration tests inside a real MuseScore Studio (headless).
#
#   MSCORE=/path/to/mscore4portable-or-AppRun tests/integration/run.sh
#
# The test plugin and the PianoRoll plugin are copied into the user plugin
# folder (PLUGINS_DIR, default ~/Documents/MuseScore4/Plugins; existing copies
# there are replaced), the fixture score is opened by MuseScore's converter,
# the test plugin runs on it, and
# the results are read from the "prtest" meta tag of the saved score.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
MSCORE="${MSCORE:-mscore4portable}"
PLUGINS_DIR="${PLUGINS_DIR:-$HOME/Documents/MuseScore4/Plugins}"
FIXTURE="${FIXTURE:-$here/fixtures/piano.mscz}"

mkdir -p "$PLUGINS_DIR"
# MuseScore does not follow symlinks when scanning for plugins: copy.
rm -rf "$PLUGINS_DIR/PianoRoll" "$PLUGINS_DIR/PianoRollTests"
cp -r "$repo/PianoRoll" "$PLUGINS_DIR/PianoRoll"
cp -r "$here/PianoRollTests" "$PLUGINS_DIR/PianoRollTests"

# MuseScore empties the folder it writes an .mscx into, so use a fresh one.
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
# MuseScore needs an X display; use xvfb-run when there is none.
wrap=()
if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then wrap=(xvfb-run -a); fi
"${wrap[@]}" "$MSCORE" "$FIXTURE" -o "$out/result.mscx" \
    --extension "musescore://extensions/v1/pianorolltests/pianorolltests.qml" >"$out.log" 2>&1 || true

if [ ! -f "$out/result.mscx" ]; then
    echo "MuseScore did not write a result. Log tail:" >&2
    tail -n 30 "$out.log" >&2
    grep -a "ERROR" "$(ls -t "$HOME"/.local/share/MuseScore/MuseScore4/logs/*.log | head -1)" | tail -n 10 >&2 || true
    exit 2
fi
report="$(sed -n '/<metaTag name="prtest">/,/<\/metaTag>/p' "$out/result.mscx" \
    | sed -e 's/.*<metaTag name="prtest">//' -e 's#</metaTag>.*##' \
    | sed -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&quot;/"/g' -e "s/&apos;/'/g" -e 's/&amp;/\&/g')"
echo "$report"
rm -f "$out.log"
echo "$report" | grep -q "^RESULT OK" || exit 1
