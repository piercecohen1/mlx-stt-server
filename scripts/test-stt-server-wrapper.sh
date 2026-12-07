#!/usr/bin/env bash
# Regression tests for scripts/stt-server:
#   1. Stale PID cleanup preserves an unrelated process whose PID was reused.
#   2. --model saves a known model name and rejects an unknown one.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
WRAPPER="$SCRIPT_DIR/stt-server"
TMP_DIR="$(mktemp -d)"
UNRELATED_PID=""

cleanup() {
    if [[ -n "$UNRELATED_PID" ]] && kill -0 "$UNRELATED_PID" 2>/dev/null; then
        kill "$UNRELATED_PID" 2>/dev/null || true
        wait "$UNRELATED_PID" 2>/dev/null || true
    fi
    rm -f "$TMP_DIR/server.pid" "$TMP_DIR/server.log" "$TMP_DIR/model"
    rmdir "$TMP_DIR" 2>/dev/null || true
}
trap cleanup EXIT

# Run the wrapper against temp files and a spare port so the test never
# touches the real server, its PID file, or the saved model choice.
wrapper() {
    env -u STT_SERVER_MODEL \
        STT_SERVER_ENV_FILE="$TMP_DIR/no-env" \
        STT_SERVER_PID_FILE="$TMP_DIR/server.pid" \
        STT_SERVER_LOG_FILE="$TMP_DIR/server.log" \
        STT_SERVER_MODEL_FILE="$TMP_DIR/model" \
        STT_SERVER_PORT=28765 \
        "$WRAPPER" "$@"
}

sleep 60 &
UNRELATED_PID=$!
printf '%s\n' "$UNRELATED_PID" > "$TMP_DIR/server.pid"

wrapper --stop

if ! kill -0 "$UNRELATED_PID" 2>/dev/null; then
    echo "FAIL: wrapper signaled unrelated process $UNRELATED_PID" >&2
    exit 1
fi
if [[ -e "$TMP_DIR/server.pid" ]]; then
    echo "FAIL: wrapper left the stale PID file in place" >&2
    exit 1
fi

echo "PASS: stale PID discarded and unrelated process preserved"

wrapper --model cohere-1 >/dev/null
if [[ "$(cat "$TMP_DIR/model")" != "cohere-1" ]]; then
    echo "FAIL: --model cohere-1 did not save the choice" >&2
    exit 1
fi
if wrapper --model no-such-model 2>/dev/null; then
    echo "FAIL: --model accepted an unknown model name" >&2
    exit 1
fi
if [[ "$(cat "$TMP_DIR/model")" != "cohere-1" ]]; then
    echo "FAIL: an unknown model name overwrote the saved choice" >&2
    exit 1
fi

echo "PASS: --model saves known names and rejects unknown ones"
