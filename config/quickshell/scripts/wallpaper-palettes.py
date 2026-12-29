#!/usr/bin/env python3
"""The colour scheme matugen would make from each wallpaper, for the
fan wallpaper picker's swatch ribbon, blades and tint
(services/WallpaperSwatches.qml).

Adapted from Umbriel (dhrruvsharma/shell, GPL-3.0), matching pikadots'
hypr/scripts/theme.sh pipeline: resize the image the same way, ask
theme-palette.py which mode/scheme/source it would use (with THEME_MODE and
THEME_SCHEME as exported by the picker), then run matugen as a dry run.

    wallpaper-palettes.py DIR NAME...

Prints one JSON line per wallpaper as soon as it's read:

    {"n": name, "m": mtime, "s": bytes, "w": width, "h": height,
     "c": {role: "#rrggbb", ...}}

with "e": 1 instead of "c" when matugen can't read the image. A line on
stdin of tab-separated names moves those names to the front of the queue.
"""

import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
from collections import deque

WORKERS = 3


def palette_script():
    configured = os.environ.get("PIKADOTS_THEME_PALETTE")
    if configured:
        return configured
    home = os.path.expanduser("~/.config/hypr/scripts/theme-palette.py")
    if os.path.exists(home):
        return home
    here = os.path.dirname(os.path.abspath(__file__))
    return os.path.normpath(os.path.join(here, "..", "..", "hypr", "scripts", "theme-palette.py"))


PALETTE = palette_script()

ROLES = (
    "background", "surface", "surface_container_lowest", "surface_container_low",
    "surface_container", "surface_container_high", "surface_container_highest",
    "on_surface", "on_surface_variant", "outline", "outline_variant",
    "primary", "on_primary", "primary_container", "on_primary_container",
    "secondary", "on_secondary", "secondary_container", "on_secondary_container",
    "tertiary", "on_tertiary", "tertiary_container", "on_tertiary_container",
    "error", "on_error", "source_color",
)


def jpeg_size(f):
    f.seek(2)
    while True:
        byte = f.read(1)
        if not byte:
            return 0, 0
        if byte != b"\xff":
            continue
        marker = f.read(1)
        while marker == b"\xff":
            marker = f.read(1)
        if not marker:
            return 0, 0
        m = marker[0]
        if m in (0xD9, 0xDA):
            return 0, 0
        if m == 0x01 or 0xD0 <= m <= 0xD7:
            continue
        length = struct.unpack(">H", f.read(2))[0]
        if 0xC0 <= m <= 0xCF and m not in (0xC4, 0xC8, 0xCC):
            f.read(1)
            h, w = struct.unpack(">HH", f.read(4))
            return w, h
        f.seek(length - 2, 1)


def image_size(path):
    """(width, height) from the file's header, or (0, 0)."""
    try:
        with open(path, "rb") as f:
            head = f.read(30)
            if head[:8] == b"\x89PNG\r\n\x1a\n":
                return struct.unpack(">II", head[16:24])
            if head[:6] in (b"GIF87a", b"GIF89a"):
                return struct.unpack("<HH", head[6:10])
            if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
                kind = head[12:16]
                if kind == b"VP8 ":
                    w, h = struct.unpack("<HH", head[26:30])
                    return w & 0x3FFF, h & 0x3FFF
                if kind == b"VP8L":
                    bits = int.from_bytes(head[21:25], "little")
                    return (bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1
                if kind == b"VP8X":
                    return int.from_bytes(head[24:27], "little") + 1, int.from_bytes(head[27:30], "little") + 1
            if head[:2] == b"\xff\xd8":
                return jpeg_size(f)
    except (OSError, struct.error):
        pass
    return 0, 0


def scheme(path, tmp):
    """matugen's palette for `path` using theme.sh's choices."""
    small = os.path.join(tmp, "small.png")
    conv = subprocess.run(
        ["magick", "-define", "jpeg:size=1024x1024", path + "[0]", "-resize", "512x512>", small],
        capture_output=True, timeout=60,
    )
    if conv.returncode != 0 or not os.path.exists(small):
        return None
    try:
        palette = subprocess.run(
            ["python3", "-I", PALETTE, small],
            capture_output=True, text=True, timeout=60,
        )
        theme = json.loads(palette.stdout)["theme"]
        mode = theme["mode"]
        kind = theme["scheme"]
        source = int(theme.get("source", 0))
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        return None
    try:
        out = subprocess.run(
            ["matugen", "image", small, "--mode", mode, "--type", kind,
             "--source-color-index", str(source), "--dry-run", "-j", "hex", "-q"],
            capture_output=True, text=True, timeout=90,
        )
        colors = json.loads(out.stdout)["colors"]
        return {r: (colors[r].get("default") or colors[r]["dark"])["color"] for r in ROLES if r in colors}
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        return None


def main():
    if len(sys.argv) < 2:
        sys.exit("usage: wallpaper-palettes.py DIR NAME...")
    folder = sys.argv[1]
    queue = deque(dict.fromkeys(sys.argv[2:]))
    lock = threading.Lock()
    out = threading.Lock()

    def listen():
        for line in sys.stdin:
            names = [n for n in line.rstrip("\n").split("\t") if n]
            with lock:
                for name in reversed(names):
                    try:
                        queue.remove(name)
                    except ValueError:
                        continue
                    queue.appendleft(name)

    def work():
        while True:
            with lock:
                if not queue:
                    return
                name = queue.popleft()
            path = os.path.join(folder, name)
            try:
                st = os.stat(path)
            except OSError:
                continue
            record = {"n": name, "m": int(st.st_mtime), "s": st.st_size}
            record["w"], record["h"] = image_size(path)
            tmp = tempfile.mkdtemp(prefix="pikadots-palette-")
            try:
                colors = scheme(path, tmp)
            finally:
                shutil.rmtree(tmp, ignore_errors=True)
            if colors:
                record["c"] = colors
            else:
                record["e"] = 1
            with out:
                print(json.dumps(record, separators=(",", ":")), flush=True)

    threading.Thread(target=listen, daemon=True).start()
    workers = [threading.Thread(target=work) for _ in range(WORKERS)]
    for t in workers:
        t.start()
    for t in workers:
        t.join()


if __name__ == "__main__":
    main()
