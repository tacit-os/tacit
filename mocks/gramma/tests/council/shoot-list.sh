#!/bin/sh
# Renders the council's screens of the mail list's top into $1 (01 to 03), in English or, with $2, in that language ("de", "hi", "id").
# Build the Mac preview first (frontend/mac-preview/run.sh or cmake --build frontend/mac-preview/build-local), so the
# translations and the palette it reads are current.
set -e
[ -n "$1" ] || { echo "usage: $0 <folder> [language]" >&2; exit 2; }
out=$(mkdir -p "$1" && cd "$1" && pwd)
here=$(cd "$(dirname "$0")" && pwd)
gramma=$(cd "$here/../.." && pwd)
sed -e "s|GRAMMA|$gramma|g" -e "s|OUTDIR|$out|g" -e "s|LANGUAGE|${2:-}|g" "$here/council-list.qml" > "$out/council-run.qml"
cd "$gramma"
QML_XHR_ALLOW_FILE_READ=1 QT_QPA_PLATFORM=offscreen qmltestrunner -input "$out/council-run.qml" \
    -import frontend/mac-preview/build-local/qml 2>&1 | grep -E "^FAIL|Actual|Expected|  Loc|Totals|TypeError|ReferenceError"
# Close-ups of the list's top at twice the size, into $1/crops.
mkdir -p "$out/crops"
for f in "$out"/0*.png; do
    sips -c 700 520 --cropOffset 64 100 "$f" --out "$out/crops/$(basename "$f")" >/dev/null
    sips -Z 1400 "$out/crops/$(basename "$f")" >/dev/null
done
