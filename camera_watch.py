#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Adapted from Serpantinum's scripts/system/camera_watch.py
# (https://github.com/ilyamiro/serpantinum), licensed under AGPL-3.0-or-later.
# This file is distributed under the GNU Affero General Public License v3.0 or later.
"""Event-driven (inotify) watcher for direct /dev/video* camera access.

Outputs one JSON line whenever camera devices or processes holding them open change:
{"cameras": ["/dev/video0"], "apps": [{"pid": "1234", "appName": "firefox", "binary": "firefox", "device": "/dev/video0"}]}
"""

import ctypes
import json
import os
import re
import select
import struct
import sys

IN_ATTRIB = 0x4
IN_CLOSE = 0x18
IN_OPEN = 0x20
IN_CREATE = 0x100
IN_DELETE = 0x200

VIDEO_NAME = re.compile(r"video\d+")
FLATPAK_SCOPE = re.compile(r"app-flatpak-(.+)-\d+\.scope")
SCRIPT_HOSTS = re.compile(r"python[\d.]*|perl|bash|sh|node|java")
MEDIA_SERVERS = {"pipewire", "wireplumber"}

libc = ctypes.CDLL(None, use_errno=True)


def read_text(path: str) -> str:
    try:
        with open(path, "rb") as f:
            return f.read().decode("utf-8", "replace")
    except OSError:
        return ""


def is_capture_camera(path: str) -> bool:
    try:
        rdev = os.stat(path).st_rdev
    except OSError:
        return False
    data = read_text(f"/run/udev/data/c{os.major(rdev)}:{os.minor(rdev)}")
    return "E:ID_V4L_CAPABILITIES=" not in data or ":capture:" in data


def list_cameras() -> set:
    try:
        names = os.listdir("/dev")
    except OSError:
        return set()
    return {f"/dev/{n}" for n in names if VIDEO_NAME.fullmatch(n) and is_capture_camera(f"/dev/{n}")}


def clean_exe(path: str) -> str:
    name = os.path.basename(path.removesuffix(" (deleted)"))
    wrapped = re.fullmatch(r"\.(.+)-wrapped_*", name)
    return wrapped.group(1) if wrapped else name


def app_info(pid: str):
    exe = clean_exe(os.readlink(f"/proc/{pid}/exe"))
    if not exe or exe in MEDIA_SERVERS:
        return None
    app_name = ""
    scope = FLATPAK_SCOPE.search(read_text(f"/proc/{pid}/cgroup"))
    if scope:
        raw_id = re.sub(r"\\x([0-9a-f]{2})", lambda m: chr(int(m.group(1), 16)), scope.group(1))
        app_name = raw_id.split(".")[-1] or raw_id
    if not app_name and exe == "electron":
        for var in read_text(f"/proc/{pid}/environ").split("\0"):
            if var.startswith("CHROME_DESKTOP="):
                app_name = var.split("=", 1)[1].removesuffix(".desktop")
                break
    if not app_name and SCRIPT_HOSTS.fullmatch(exe):
        argv = read_text(f"/proc/{pid}/cmdline").split("\0")
        if len(argv) > 1 and argv[1] and not argv[1].startswith("-"):
            app_name = clean_exe(argv[1])
    if not app_name:
        app_name = exe
    return {"pid": pid, "appName": app_name, "binary": exe}


def direct_users(cam_paths: set) -> list:
    if not cam_paths:
        return []
    found = []
    seen = set()
    try:
        pids = os.listdir("/proc")
    except OSError:
        return []
    for pid in pids:
        if not pid.isdigit():
            continue
        try:
            fds = os.listdir(f"/proc/{pid}/fd")
        except OSError:
            continue
        for fd in fds:
            try:
                target = os.readlink(f"/proc/{pid}/fd/{fd}")
            except OSError:
                continue
            if target not in cam_paths:
                continue
            try:
                info = app_info(pid)
            except OSError:
                continue
            if not info:
                break
            key = (info["pid"], target)
            if key not in seen:
                seen.add(key)
                info["device"] = target
                found.append(info)
            break
    found.sort(key=lambda x: (x["appName"].lower(), x["pid"]))
    return found


def main():
    fd = libc.inotify_init1(os.O_CLOEXEC | os.O_NONBLOCK)
    if fd < 0:
        sys.exit(1)

    def watch(path: str, mask: int) -> int:
        return libc.inotify_add_watch(fd, os.fsencode(path), mask)

    dev_wd = watch("/dev", IN_CREATE | IN_DELETE | IN_ATTRIB)
    poller = select.poll()
    poller.register(fd, select.POLLIN)
    poller.register(sys.stdout.fileno(), 0)

    cam_paths = set()
    refresh = True
    last_payload = None

    while True:
        if refresh:
            cam_paths = list_cameras()
            for p in cam_paths:
                watch(p, IN_OPEN | IN_CLOSE)

        payload = {
            "cameras": sorted(cam_paths),
            "apps": direct_users(cam_paths),
        }
        if payload != last_payload:
            print(json.dumps(payload), flush=True)
            last_payload = payload

        changed = refresh = False
        while not changed:
            if any(ready != fd for ready, _ in poller.poll()):
                return
            try:
                data = os.read(fd, 65536)
            except BlockingIOError:
                continue
            pos = 0
            while pos < len(data):
                wd, _, _, length = struct.unpack_from("iIII", data, pos)
                name = data[pos + 16:pos + 16 + length].rstrip(b"\0").decode("utf-8", "replace")
                pos += 16 + length
                if wd != dev_wd:
                    changed = True
                elif VIDEO_NAME.fullmatch(name):
                    changed = refresh = True


if __name__ == "__main__":
    main()
