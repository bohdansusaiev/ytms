#!/bin/zsh
# Everything `swift test` runs, in processes side by side: under a minute rather than several.
#   ./scripts/test.sh              all tests, as often as CI runs them
#   ./scripts/test.sh --fuzz 200   and the pages' fuzz test 200 rounds, 8 processes sharing them
# Each part gets a home and settings of its own: a home alone doesn't part their settings, which macOS otherwise keeps in
# one process for all, so tests read what others had just written. That made them fail now and then.
set -u
cd "${0:a:h:h}"
swift build --build-tests || exit 1

LOGS=$(mktemp -d) ; trap 'rm -rf "$LOGS"' EXIT
part() {   # name, tests to run, tests to leave out, fuzz rounds
    local home="$LOGS/$1-home" log="$LOGS/$1.log"
    mkdir -p "$home/Library/Preferences" "$home/tmp"
    env __CFPREFERENCES_AVOID_DAEMON=1 CFFIXED_USER_HOME="$home" TMPDIR="$home/tmp/" ${4:+YTMS_FUZZ_ROUNDS=$4} \
        swift test --skip-build --ignore-lock --filter "$2" ${3:+--skip} ${3:+"$3"} > "$log" 2>&1
    local status_=$?
    # A filter that no longer matches anything passes, having run nothing.
    grep -qE "Test run with [1-9]" "$log" || status_=1
    if (( status_ )); then
        touch "$LOGS/failed"
        print "✘ $1"; grep -E "✘|error:|SEED" "$log" || tail -20 "$log"
    else
        print "✔ $1: $(grep -oE 'Test run with .*' "$log")"
    fi
}

# The slowest window tests alone, the rest together, so that none is left out when one is added.
PAGES='fuzzPages' BARS='noPageIsShorter' OUTLINES='outline' JOURNEYS='(backIsAt|reloadingKeeps|aBigLibrary|theSidebarGoes)'
part YTMKit '^YTMKitTests\.' &
part ytms '^ytmsTests\.' &
part pages "^ytmsUITests\..*$PAGES" &
part bars "^ytmsUITests\..*$BARS" &
part outlines "^ytmsUITests\..*$OUTLINES" &
part journeys "^ytmsUITests\..*$JOURNEYS" &
part windows '^ytmsUITests\.' "($PAGES|$BARS|$OUTLINES|$JOURNEYS)" &
wait
if [[ ${1:-} == --fuzz ]]; then
    for n in {1..8}; do part "fuzz $n" "^ytmsUITests\..*$PAGES" "" $(( (${2:-200} + 7) / 8 )) & done
    wait
fi
[[ ! -e "$LOGS/failed" ]]
