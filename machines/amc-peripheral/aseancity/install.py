"""Stage a trusted, private release from stdin and switch both halves together."""

import argparse
import fcntl
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import zipfile

MAX_BYTES = 1024**3
REQUIRED = (
    "server/play.mjs",
    "server/dedicated.ts",
    "node_modules/ws/package.json",
    "dist/host/traffic.mjs",
    "dist/release/index.html",
)


def stage(root, digest, source):
    # Use a private copy for both hashing and extraction. Never restore archive
    # permissions, devices, symlinks or paths outside the staging directory.
    with tempfile.TemporaryFile(dir=root) as archive:
        checksum = hashlib.sha256()
        while chunk := source.read(1024 * 1024):
            if archive.tell() + len(chunk) > MAX_BYTES:
                raise ValueError("ZIP exceeds 1 GiB")
            checksum.update(chunk)
            archive.write(chunk)
        if checksum.hexdigest() != digest:
            raise ValueError("SHA-256 mismatch")
        if (root / digest).exists():
            return
        with (
            zipfile.ZipFile(archive) as bundle,
            tempfile.TemporaryDirectory(dir=root) as tmp,
        ):
            if (
                len(bundle.filelist) > 20000
                or sum(i.file_size for i in bundle.filelist) > MAX_BYTES
            ):
                raise ValueError("Release exceeds extraction limits")
            for info in bundle.infolist():
                path = Path(info.filename)
                kind = stat.S_IFMT(info.external_attr >> 16)
                if (
                    path.is_absolute()
                    or ".." in path.parts
                    or kind not in (0, stat.S_IFREG, stat.S_IFDIR)
                ):
                    raise ValueError("Unsafe ZIP entry")
                if info.is_dir():
                    continue
                dest = Path(tmp) / path
                dest.parent.mkdir(parents=True, exist_ok=True)
                with bundle.open(info) as src, dest.open("xb") as out:
                    shutil.copyfileobj(src, out)
            for name in REQUIRED:
                if not (Path(tmp) / name).is_file():
                    raise ValueError(f"Missing {name}")
            os.chmod(tmp, 0o750)
            os.rename(tmp, root / digest)


def switch(root, digest):
    pending = root / ".next"
    pending.unlink(missing_ok=True)
    pending.symlink_to(digest)
    pending.replace(root / "current")


def get(port, path):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=2)
    try:
        conn.request("GET", path)
        response = conn.getresponse()
        if response.status != 200:
            raise ValueError(f"{path} returned {response.status}")
        return response.read(256 * 1024)
    finally:
        conn.close()


def restart(port):
    subprocess.run(["systemctl", "restart", "aseancity.service"], check=True)
    deadline = time.monotonic() + 15
    while True:
        try:
            status = json.loads(get(port, "/api/v1/status"))
            marker = (
                b'action="/login"' if status["private"] else b'content="/multiplayer"'
            )
            if status["maxPlayers"] != 100 or marker not in get(port, "/"):
                raise ValueError("Unexpected game page or capacity")
            get(port, "/readyz")
            return
        except (OSError, http.client.HTTPException, KeyError, ValueError):
            if time.monotonic() >= deadline:
                raise
            time.sleep(0.5)


def activate(root, digest, port):
    if not (root / digest / "server/play.mjs").is_file():
        raise ValueError("Unknown release")
    current = root / "current"
    previous = os.readlink(current) if current.is_symlink() else None
    switch(root, digest)
    try:
        restart(port)
    except (Exception, KeyboardInterrupt):
        if previous:
            print(f"Restoring {previous}", file=sys.stderr)
            switch(root, previous)
            restart(port)
        else:
            current.unlink()
            subprocess.run(["systemctl", "stop", "aseancity.service"], check=True)
        raise
    print(f"Active: {digest}  Previous: {previous or 'none'}")


def main():
    parser = argparse.ArgumentParser(prog="aseancity-install")
    parser.add_argument("root", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("port", type=int, help=argparse.SUPPRESS)
    parser.add_argument(
        "sha256", help="release SHA-256, with the ZIP supplied on stdin"
    )
    parser.add_argument(
        "--rollback", action="store_true", help="activate a previously installed digest"
    )
    args = parser.parse_args()
    if not re.fullmatch("[0-9a-f]{64}", args.sha256):
        parser.error("expected a lowercase SHA-256 digest")
    os.umask(0o027)
    with (args.root / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not args.rollback:
            stage(args.root, args.sha256, sys.stdin.buffer)
        activate(args.root, args.sha256, args.port)


if __name__ == "__main__":
    main()
