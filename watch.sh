#!/bin/sh
# builds the site, serves dist with live reload, and rebuilds when a source file changes.
# extra arguments go to live-server: ./watch.sh --no-browser --port=8090
set -u

WATCHED="Makefile build.mk zpw.mk content.js updates.js index.js index.css index.html posts assets decks build-artifact"
POLL_SECONDS=1

STAGE=$(mktemp -d)
BUILD_LOG="$STAGE.log"
SERVER_PID=""

stop() {
    trap - INT TERM EXIT
    [ -n "$SERVER_PID" ] && kill -TERM -- "-$SERVER_PID" 2>/dev/null
    find "$STAGE" -delete 2>/dev/null
    rm -f "$BUILD_LOG"
    exit 0
}
trap stop INT TERM EXIT

signature() {
    # shellcheck disable=SC2086
    find $WATCHED -type f -exec cksum {} + 2>/dev/null | sort | cksum
}

# builds into a temp dir and syncs into dist, so live-server keeps watching the same folder
build() {
    echo "[watch] building"
    if ! make DIST="$STAGE" >"$BUILD_LOG" 2>&1; then
        echo "[watch] build failed, serving the last good version:"
        tail -n 15 "$BUILD_LOG"
        return 1
    fi

    mkdir -p dist
    rsync -a --delete "$STAGE"/ dist/
    echo "[watch] done"
}

build
mkdir -p dist
(cd dist && exec setsid npx --yes live-server "$@") &
SERVER_PID=$!

last=$(signature)
while true; do
    sleep "$POLL_SECONDS"
    now=$(signature)
    [ "$now" = "$last" ] && continue
    last=$now
    build
done
