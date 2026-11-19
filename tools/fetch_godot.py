#!/usr/bin/env python3
"""Downloads what CI needs to export the game, without the 1.3 GB template package:

  - the Godot editor (headless exports):  --editor DIR   -> DIR/godot
  - the Linux and Windows release templates only, read straight out of the remote .tpz (a zip) with HTTP
    range requests:  --templates DIR   -> DIR/linux_release.x86_64, DIR/windows_release_x86_64.exe, DIR/version.txt

Usage: tools/fetch_godot.py --version 4.7.2 [--editor DIR] [--templates DIR]
"""
import argparse, io, os, stat, struct, sys, urllib.request, zipfile, zlib

BASE = "https://github.com/godotengine/godot/releases/download/{v}-stable/"
WANTED = ["templates/linux_release.x86_64", "templates/windows_release_x86_64.exe", "templates/version.txt"]


def get(url, start=None, end=None):
    req = urllib.request.Request(url, headers={"User-Agent": "paper-arena-ci"})
    if start is not None:
        req.add_header("Range", "bytes=%d-%d" % (start, end))
    with urllib.request.urlopen(req) as r:
        return r.read(), r.geturl(), r.headers


def remote_size(url):
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "paper-arena-ci"})
    with urllib.request.urlopen(req) as r:
        return int(r.headers["Content-Length"]), r.geturl()


def fetch_templates(version, dest):
    url = BASE.format(v=version) + "Godot_v%s-stable_export_templates.tpz" % version
    size, url = remote_size(url)
    tail, _, _ = get(url, max(0, size - 65536), size - 1)
    eocd = tail.rfind(b"PK\x05\x06")
    if eocd < 0:
        sys.exit("no zip directory found")
    cd_size, cd_offset = struct.unpack("<II", tail[eocd + 12:eocd + 20])
    if cd_offset == 0xFFFFFFFF:   # zip64
        loc = tail.rfind(b"PK\x06\x07")
        z64_offset = struct.unpack("<Q", tail[loc + 8:loc + 16])[0]
        rec, _, _ = get(url, z64_offset, z64_offset + 55)
        cd_size, cd_offset = struct.unpack("<QQ", rec[40:56])
    cd, _, _ = get(url, cd_offset, cd_offset + cd_size - 1)
    entries = {}
    p = 0
    while p + 46 <= len(cd) and cd[p:p + 4] == b"PK\x01\x02":
        method, = struct.unpack("<H", cd[p + 10:p + 12])
        csize, usize = struct.unpack("<II", cd[p + 20:p + 28])
        nlen, elen, clen = struct.unpack("<HHH", cd[p + 28:p + 34])
        off, = struct.unpack("<I", cd[p + 42:p + 46])
        name = cd[p + 46:p + 46 + nlen].decode()
        extra = cd[p + 46 + nlen:p + 46 + nlen + elen]
        # zip64 extra field: the real sizes / offset
        q = 0
        while q + 4 <= len(extra):
            hid, hlen = struct.unpack("<HH", extra[q:q + 4])
            if hid == 1:
                vals = extra[q + 4:q + 4 + hlen]
                k = 0
                if usize == 0xFFFFFFFF:
                    usize = struct.unpack("<Q", vals[k:k + 8])[0]; k += 8
                if csize == 0xFFFFFFFF:
                    csize = struct.unpack("<Q", vals[k:k + 8])[0]; k += 8
                if off == 0xFFFFFFFF:
                    off = struct.unpack("<Q", vals[k:k + 8])[0]; k += 8
            q += 4 + hlen
        entries[name] = (method, csize, usize, off)
        p += 46 + nlen + elen + clen
    os.makedirs(dest, exist_ok=True)
    for name in WANTED:
        if name not in entries:
            sys.exit("not in the template package: %s (has: %s)" % (name, ", ".join(sorted(entries)[:20])))
        method, csize, usize, off = entries[name]
        head, _, _ = get(url, off, off + 29)
        nlen, elen = struct.unpack("<HH", head[26:30])
        start = off + 30 + nlen + elen
        data, _, _ = get(url, start, start + csize - 1)
        if method == 8:
            data = zlib.decompressobj(-15).decompress(data)
        elif method != 0:
            sys.exit("unsupported compression %d for %s" % (method, name))
        out = os.path.join(dest, os.path.basename(name))
        with open(out, "wb") as f:
            f.write(data)
        os.chmod(out, os.stat(out).st_mode | stat.S_IXUSR)
        print("template %s (%.1f MB)" % (out, len(data) / 1e6))


def fetch_editor(version, dest):
    url = BASE.format(v=version) + "Godot_v%s-stable_linux.x86_64.zip" % version
    data, _, _ = get(url)
    os.makedirs(dest, exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        name = [n for n in z.namelist() if n.endswith("linux.x86_64")][0]
        out = os.path.join(dest, "godot")
        with open(out, "wb") as f:
            f.write(z.read(name))
    os.chmod(out, 0o755)
    print("editor %s" % out)


if __name__ == "__main__":
    a = argparse.ArgumentParser()
    a.add_argument("--version", required=True)
    a.add_argument("--editor")
    a.add_argument("--templates")
    args = a.parse_args()
    if args.editor:
        fetch_editor(args.version, args.editor)
    if args.templates:
        fetch_templates(args.version, args.templates)
