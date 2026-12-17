#!/bin/bash
#
# The end-to-end tests (Tests/ytmsE2ETests): packages ytms-e2e.app, then launches it as a person would, against a pretend
# YouTube Music. It's an app of its own, with its own settings, data and port, so it can run beside an installed ytms
# and a ytms-dev. It's a background app, its window behind all others and deaf to the mouse, and silent, so it doesn't get
# in the way of whoever is at this Mac; a run fails if it ever comes to the front. Afterwards it's gone, with all it made.
# Usage: scripts/e2e.sh [name of a test]
#
set -euo pipefail
cd "$(dirname "$0")/.."

ID=com.kasvith.ytms.e2e
APP="$PWD/dist/ytms-e2e.app"
LOGS="$PWD/dist/e2e-logs"
YTMS_E2E_FOLDER="$(mktemp -d)"
export YTMS_E2E_FOLDER

cleanup() {
    status=$?
    # Still running after a test that was stopped itself. By pid, and only if that's still the app.
    for pid in $(cat "$YTMS_E2E_FOLDER/pids" 2>/dev/null); do
        case "$(ps -o comm= -p "$pid")" in "$APP"/*) kill -9 "$pid" ;; esac
    done
    rm -rf "$LOGS"
    if [ "$status" != 0 ]; then   # its log, one a launch, samples and crash reports are kept for whoever looks into it
        mkdir -p "$LOGS"
        mv "$YTMS_E2E_FOLDER"/*.sample.txt "$LOGS" 2>/dev/null || true
        mv ~/Library/Logs/DiagnosticReports/ytms-e2e-*.ips "$LOGS" 2>/dev/null || true
        for log in "$YTMS_E2E_FOLDER"/*/Library/"Application Support"/ytms/Logs/*.log; do
            [ -f "$log" ] && cp "$log" "$LOGS/$(basename "${log%%/Library/*}").log"
        done
        echo "✗ The app's logs: $LOGS" >&2
    fi
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP" >/dev/null 2>&1 || true
    defaults delete "$ID" 2>/dev/null || true
    rm -rf "$YTMS_E2E_FOLDER" "$APP" ~/Library/Preferences/"$ID".plist "$(getconf DARWIN_USER_CACHE_DIR)$ID" \
        "$(getconf DARWIN_USER_TEMP_DIR)$ID.savedState"
}
trap cleanup EXIT

# Signed ad hoc, as in CI: it has nothing in the Keychain for a signature to keep.
YTMS_SIGN_IDENTITY=- ./scripts/package.sh --e2e
# With package.sh's own flags, or each would build the app again for itself.
swift test -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker \
    -Xswiftc "$(xcrun --sdk macosx --show-sdk-path)" --filter "ytmsE2ETests.*${1:-}"
