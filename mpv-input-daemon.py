#!/usr/bin/env python3
"""
Daemon that reads USB macro pad input events and forwards them
to mpv via its JSON IPC socket.

Devices:
  /dev/input/event4 - KEY_LEFT (105), KEY_RIGHT (106)
  /dev/input/event6 - KEY_PREVIOUSSONG (165), KEY_NEXTSONG (163)

mpv IPC socket: /tmp/mpv-socket
"""

import glob
import json
import os
import select
import socket
import struct
import sys
import time

# evdev event format: struct input_event
# On 64-bit: timeval is 2x long (16 bytes) + unsigned short + unsigned short + signed int = 24 bytes
EVENT_FORMAT = "llHHi"
EVENT_SIZE = struct.calcsize(EVENT_FORMAT)

EV_KEY = 0x01
KEY_DOWN = 1  # key press (not repeat or release)

MPV_SOCKET = "/tmp/mpv-socket"
WATCH_DIR = os.environ.get("WATCH_DIR", "/mnt/unraid/R-DMOutput")

EVENT_DEVICES = ["/dev/input/event4", "/dev/input/event6"]

# Keys that are handled directly via mpv commands
BRIGHTNESS_DOWN_KEY = 105  # KEY_LEFT -> brightness -1
BRIGHTNESS_TOGGLE_KEY = 106  # KEY_RIGHT -> toggle brightness 0/100

# Keys for video navigation
NAV_KEYS = {
    165: -1,  # KEY_PREVIOUSSONG -> previous video
    163:  1,  # KEY_NEXTSONG -> next video
}


def get_video_list():
    """Scan watch dir for .mp4 files, sorted by mtime (newest first)."""
    files = glob.glob(os.path.join(WATCH_DIR, "**", "*RGBD.mp4"), recursive=True)
    files.sort(key=lambda f: os.path.getmtime(f), reverse=True)
    return files


def get_current_path(mpv_sock):
    """Ask mpv for the currently playing file path."""
    try:
        mpv_sock.setblocking(True)
        # Drain any pending data first
        mpv_sock.settimeout(0.1)
        try:
            while mpv_sock.recv(4096):
                pass
        except (socket.timeout, BlockingIOError):
            pass

        mpv_sock.settimeout(2.0)
        cmd = json.dumps({"command": ["get_property", "path"]}) + "\n"
        mpv_sock.sendall(cmd.encode())
        resp = b""
        while b"\n" not in resp:
            chunk = mpv_sock.recv(4096)
            if not chunk:
                break
            resp += chunk
        mpv_sock.setblocking(False)
        data = json.loads(resp.decode().strip().split("\n")[-1])
        return data.get("data", "")
    except Exception as e:
        print(f"Failed to get current path: {e}", flush=True)
        mpv_sock.setblocking(False)
        return ""


def connect_mpv():
    """Connect to mpv IPC socket. Returns socket or None."""
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.connect(MPV_SOCKET)
        s.setblocking(False)
        return s
    except (socket.error, OSError) as e:
        print(f"Cannot connect to mpv socket: {e}", flush=True)
        return None


def send_command(mpv_sock, cmd):
    """Send a JSON command to mpv. Returns False if send failed."""
    try:
        payload = json.dumps(cmd) + "\n"
        mpv_sock.sendall(payload.encode())
        return True
    except (socket.error, OSError, BrokenPipeError) as e:
        print(f"Send failed: {e}", flush=True)
        return False


def open_devices():
    """Open all event devices. Returns dict of {fd: file_object}."""
    devices = {}
    for path in EVENT_DEVICES:
        try:
            f = open(path, "rb")
            devices[f.fileno()] = f
            print(f"Opened {path} (fd={f.fileno()})", flush=True)
        except (OSError, IOError) as e:
            print(f"Cannot open {path}: {e}", flush=True)
    return devices


def handle_nav(mpv_sock, direction):
    """Handle prev/next video navigation."""
    videos = get_video_list()
    if not videos:
        send_command(mpv_sock, {"command": ["show-text", "No videos found", 2000]})
        return

    current = get_current_path(mpv_sock)
    try:
        idx = videos.index(current)
    except ValueError:
        # Current file not in list, start from newest
        idx = 0

    new_idx = (idx + direction) % len(videos)
    new_file = videos[new_idx]
    name = os.path.basename(new_file)

    print(f"Switching to video [{new_idx+1}/{len(videos)}]: {name}", flush=True)
    send_command(mpv_sock, {"command": ["loadfile", new_file]})
    send_command(mpv_sock, {"command": ["show-text", f"[{new_idx+1}/{len(videos)}] {name}", 3000]})


def main():
    print("mpv-input-daemon starting", flush=True)
    print(f"Watch dir: {WATCH_DIR}", flush=True)
    print(f"Event struct size: {EVENT_SIZE} bytes", flush=True)

    devices = open_devices()
    if not devices:
        print("No input devices available, exiting", flush=True)
        sys.exit(1)

    mpv_sock = None

    while True:
        # Ensure mpv connection
        if mpv_sock is None:
            mpv_sock = connect_mpv()
            if mpv_sock is None:
                time.sleep(2)
                continue

        # Wait for input events (timeout allows reconnection checks)
        try:
            readable, _, _ = select.select(list(devices.keys()), [], [], 5.0)
        except (ValueError, OSError):
            for f in devices.values():
                try:
                    f.close()
                except OSError:
                    pass
            devices = open_devices()
            if not devices:
                print("Lost all input devices, waiting...", flush=True)
                time.sleep(5)
                devices = open_devices()
                if not devices:
                    sys.exit(1)
            continue

        for fd in readable:
            try:
                data = devices[fd].read(EVENT_SIZE)
            except (OSError, IOError):
                continue

            if not data or len(data) < EVENT_SIZE:
                continue

            _sec, _usec, ev_type, ev_code, ev_value = struct.unpack(EVENT_FORMAT, data)

            if ev_type != EV_KEY or ev_value != KEY_DOWN:
                continue

            if ev_code == BRIGHTNESS_DOWN_KEY:
                cmd = {"command": ["add", "brightness", -1]}
                print(f"Key {ev_code} -> brightness -1", flush=True)
                ok = send_command(mpv_sock, cmd)
                if ok:
                    send_command(mpv_sock, {"command": ["show-text", "Brightness -", 1000]})
                if not ok:
                    try:
                        mpv_sock.close()
                    except OSError:
                        pass
                    mpv_sock = None

            elif ev_code == BRIGHTNESS_TOGGLE_KEY:
                cmd = {"command": ["cycle-values", "brightness", "-100", "0"]}
                print(f"Key {ev_code} -> brightness toggle 0/100", flush=True)
                ok = send_command(mpv_sock, cmd)
                if ok:
                    send_command(mpv_sock, {"command": ["show-text", "Brightness Toggle", 1000]})
                if not ok:
                    try:
                        mpv_sock.close()
                    except OSError:
                        pass
                    mpv_sock = None

            elif ev_code in NAV_KEYS:
                direction = NAV_KEYS[ev_code]
                print(f"Key {ev_code} -> nav {direction:+d}", flush=True)
                try:
                    handle_nav(mpv_sock, direction)
                except Exception as e:
                    print(f"Nav error: {e}", flush=True)
                    try:
                        mpv_sock.close()
                    except OSError:
                        pass
                    mpv_sock = None


if __name__ == "__main__":
    main()
