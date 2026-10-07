#!/bin/bash
# video-monitor.sh - Monitor a directory for .mp4 files, play the newest in a loop.
# Usage: video-monitor.sh <directory>
# Designed to run as a systemd service. Calls ~/run3d.sh for playback.

set -euo pipefail

# Support colon-separated WATCH_DIRS; fall back to WATCH_DIR for compat
if [[ -n "${WATCH_DIRS:-}" ]]; then
    IFS=':' read -ra DIRS <<< "$WATCH_DIRS"
elif [[ -n "${1:-}" || -n "${WATCH_DIR:-}" ]]; then
    DIRS=("${1:-$WATCH_DIR}")
else
    echo "Usage: $0 <directory> or set WATCH_DIRS / WATCH_DIR" >&2; exit 1
fi
POLL_INTERVAL="${POLL_INTERVAL:-5}"
STABLE_CHECKS="${STABLE_CHECKS:-3}"
STABLE_INTERVAL="${STABLE_INTERVAL:-2}"
HDMI_STATUS_DIR="/sys/class/drm"
MPV_PID=""
MPV_SOCKET="/tmp/mpv-socket"

log() { echo "[$(date '+%H:%M:%S')] $*"; }
err() { echo "[$(date '+%H:%M:%S')] ERROR: $*" >&2; }

cleanup() {
    log "Shutting down..."
    if [[ -n "$MPV_PID" ]] && kill -0 "$MPV_PID" 2>/dev/null; then
        kill "$MPV_PID" 2>/dev/null
        wait "$MPV_PID" 2>/dev/null || true
    fi
    exit 0
}
trap cleanup SIGTERM SIGINT

# Wait for all watch directories to be accessible (handles NFS mount delays)
wait_for_dirs() {
    for dir in "${DIRS[@]}"; do
        while [[ ! -d "$dir" ]]; do
            log "Waiting for $dir to become accessible..."
            sleep "$POLL_INTERVAL"
        done
    done
}

# Find the newest .mp4 by mtime across all watch directories.
find_newest() {
    # Run in subshell without pipefail to avoid SIGPIPE from head closing sort
    ( set +o pipefail
      find "${DIRS[@]}" -maxdepth 3 -name '*RGBD.mp4' -not -name '_tmp_*' -printf '%T@ %p\n' 2>/dev/null \
          | sort -rn 2>/dev/null \
          | head -1 \
          | cut -d' ' -f2-
    ) || true
}

# Wait for file size to stabilize (NFS write protection)
wait_stable() {
    local file="$1"
    local prev_size=-1
    local checks=0

    while (( checks < STABLE_CHECKS )); do
        local size
        size=$(stat -c%s "$file" 2>/dev/null) || return 1
        if [[ "$size" == "$prev_size" ]]; then
            (( checks++ ))
        else
            checks=0
            prev_size="$size"
        fi
        sleep "$STABLE_INTERVAL"
    done
    return 0
}

# Check if any HDMI monitor is connected
monitor_connected() {
    for status in "$HDMI_STATUS_DIR"/card*-HDMI*/status; do
        [[ -f "$status" ]] && [[ "$(cat "$status" 2>/dev/null)" == "connected" ]] && return 0
    done
    return 1
}

# Wait until a monitor is connected
wait_for_monitor() {
    while ! monitor_connected; do
        log "No monitor connected. Waiting..."
        sleep "$POLL_INTERVAL"
    done
    log "Monitor connected."
}

# Kill playback if running
kill_player() {
    if [[ -n "$MPV_PID" ]] && kill -0 "$MPV_PID" 2>/dev/null; then
        log "Stopping playback (PID $MPV_PID)."
        kill "$MPV_PID" 2>/dev/null
        # Wait briefly for graceful exit, then force kill
        local i=0
        while (( i < 10 )) && kill -0 "$MPV_PID" 2>/dev/null; do
            sleep 0.2
            (( i++ ))
        done
        if kill -0 "$MPV_PID" 2>/dev/null; then
            log "Force killing mpv (PID $MPV_PID)."
            kill -9 "$MPV_PID" 2>/dev/null
        fi
        wait "$MPV_PID" 2>/dev/null || true
        MPV_PID=""
    fi
}

# Send loadfile command to mpv via IPC socket (avoids kill/restart and DRM re-init)
mpv_loadfile() {
    local file="$1"
    python3 -c "
import socket, json, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect('$MPV_SOCKET')
s.sendall((json.dumps({'command': ['loadfile', sys.argv[1]]}) + '\n').encode())
s.close()
" "$file" 2>/dev/null
}

# --- Main loop ---

log "Video monitor starting. Watching: ${DIRS[*]}"
wait_for_dirs

CURRENT_FILE=""

while true; do
    # Wait for monitor before doing anything
    if ! monitor_connected; then
        kill_player
        CURRENT_FILE=""
        wait_for_monitor
    fi

    # Check directories are still accessible (NFS drop recovery)
    for dir in "${DIRS[@]}"; do
        if [[ ! -d "$dir" ]]; then
            err "$dir gone, waiting for recovery..."
            CURRENT_FILE=""
            while [[ ! -d "$dir" ]]; do sleep "$POLL_INTERVAL"; done
            log "$dir recovered."
        fi
    done

    NEWEST=$(find_newest)

    if [[ -z "$NEWEST" ]]; then
        log "No RGBD.mp4 files found. Waiting..."
        sleep "$POLL_INTERVAL"
        continue
    fi

    # Switch to new file if different from current
    if [[ "$NEWEST" != "$CURRENT_FILE" ]]; then
        log "New video detected: $(basename "$NEWEST")"
        if ! wait_stable "$NEWEST"; then
            err "File disappeared during stability check, retrying..."
            sleep "$POLL_INTERVAL"
            continue
        fi
        CURRENT_FILE="$NEWEST"
        log "File stable. Size: $(stat -c%s "$CURRENT_FILE" 2>/dev/null || echo '?') bytes"
    fi

    # Loop seamlessly (--loop-file seeks to start without re-initing DRM)
    log "Playing (loop): $(basename "$CURRENT_FILE")"
    ~/run3d.sh "$CURRENT_FILE" --loop-file=inf &
    MPV_PID=$!

    # Poll for new videos while playing; interrupt if one appears
    NEW_VIDEO=""
    while kill -0 "$MPV_PID" 2>/dev/null; do
        sleep "$POLL_INTERVAL"

        # Stop playback if monitor disconnected
        if ! monitor_connected; then
            kill_player
            CURRENT_FILE=""
            break
        fi

        dirs_ok=true
        for dir in "${DIRS[@]}"; do
            if [[ ! -d "$dir" ]]; then
                err "$dir gone during playback, stopping player..."
                dirs_ok=false
                break
            fi
        done
        if [[ "$dirs_ok" != true ]]; then
            kill "$MPV_PID" 2>/dev/null; wait "$MPV_PID" 2>/dev/null || true
            MPV_PID=""
            CURRENT_FILE=""
            break
        fi

        NEWEST=$(find_newest)
        if [[ -n "$NEWEST" && "$NEWEST" != "$CURRENT_FILE" ]]; then
            log "New video detected during playback: $(basename "$NEWEST")"
            if wait_stable "$NEWEST"; then
                log "Switching via IPC: $(basename "$NEWEST")"
                if mpv_loadfile "$NEWEST"; then
                    CURRENT_FILE="$NEWEST"
                    log "File stable. Size: $(stat -c%s "$CURRENT_FILE" 2>/dev/null || echo '?') bytes"
                else
                    err "IPC loadfile failed, will retry next poll."
                fi
            fi
        fi
    done

    # Wait for player to finish if it's still running (normal end-of-file)
    if [[ -n "$MPV_PID" ]]; then
        wait "$MPV_PID" 2>/dev/null || true
        MPV_PID=""
    fi

    # Brief pause to prevent tight loop on corrupt/unplayable files
    sleep 0.5
done
