#!/bin/sh
set -eu

app_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
build_dir="${1:-$app_dir/frontend/mac-preview/build-local}"
input="${2:-$app_dir/frontend/tests}"
fixture_dir=$(mktemp -d /tmp/gramma-qml.XXXXXX)
export GRAMMA_SOCKET="$fixture_dir/mail.sock"
python3 "$app_dir/tests/fixtures/preview_image_socket.py" "$GRAMMA_SOCKET" &
socket_pid=$!
cleanup() {
    kill "$socket_pid" 2>/dev/null || true
    wait "$socket_pid" 2>/dev/null || true
    rm -rf "$fixture_dir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
attempt=0
until [ -S "$GRAMMA_SOCKET" ]; do
    attempt=$((attempt + 1))
    [ "$attempt" -lt 50 ] && kill -0 "$socket_pid"
    sleep .1
done
QT_QPA_PLATFORM=${QT_QPA_PLATFORM:-offscreen} qmltestrunner -input "$input" -import "$build_dir/qml"
