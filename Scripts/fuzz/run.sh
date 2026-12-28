#!/bin/bash
# Runs the fuzz targets side by side, one process each, after Scripts/fuzz/build.sh.
# Usage: run.sh [seconds] [first seed] [targets...]; a number after a target gives it other seeds.
export ICE_FUZZ_DIR="${ICE_FUZZ_DIR:-${TMPDIR:-/tmp}/ice-fuzz}"
seconds="${1:-30}"
seed="${2:-1}"
shift 2 2>/dev/null || shift $#
[ $# -gt 0 ] || set -- concealer1 concealer2 migration settings items overlay wallpaper glyphs service hover
binary="$ICE_FUZZ_DIR/dd/Build/Products/Debug/Ice.app/Contents/MacOS/Ice"
failed="$ICE_FUZZ_DIR/failed"
rm -f "$failed"
for target in "$@"; do
    (
        out="$ICE_FUZZ_DIR/out-$target"
        # The alarm ends a target that hangs.
        perl -e 'alarm shift; exec @ARGV' $((seconds + 25)) \
            "$binary" "$target" "$seconds" $((seed + 10#0${target##*[a-z]} * 10000)) > "$out" 2> "$ICE_FUZZ_DIR/err-$target"
        code=$?
        echo "$target exit $code: $(grep cases "$out") $(grep -m1 Fatal "$ICE_FUZZ_DIR/err-$target")"
        if [ $code -ne 0 ] || ! grep -q "\[\]" "$out"; then
            echo "  last input: $(cut -c1-400 "$ICE_FUZZ_DIR/last-$target")"
            touch "$failed"
        fi
    ) &
done
wait
rm -f "$HOME"/Library/Preferences/com.example.IceFuzz.*.plist
[ ! -e "$failed" ]
