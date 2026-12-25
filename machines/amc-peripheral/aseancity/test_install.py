"""Exercise release handling without systemd or a copy of the private game."""

import hashlib
import io
import os
from pathlib import Path
import stat
import tempfile
import unittest
from unittest.mock import call, patch
import zipfile

import install


def bundle(extra=None, missing=None):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as archive:
        for name in install.REQUIRED:
            if name != missing:
                archive.writestr(name, "fixture")
        if extra:
            archive.writestr(extra, "other")
    data.seek(0)
    return hashlib.sha256(data.getvalue()).hexdigest(), data


class InstallerTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def test_staging_is_idempotent_and_does_not_activate(self):
        digest, data = bundle()
        for _ in range(2):
            data.seek(0)
            install.stage(self.root, digest, data)
        self.assertEqual(list(self.root.iterdir()), [self.root / digest])
        self.assertEqual(
            (self.root / digest / "server/play.mjs").read_text(), "fixture"
        )

    def test_invalid_uploads_leave_no_release(self):
        link = zipfile.ZipInfo("dist/release/leak")
        link.external_attr = (stat.S_IFLNK | 0o777) << 16
        for digest, data in (
            ("0" * 64, bundle()[1]),
            bundle(missing="server/play.mjs"),
            bundle(missing="dist/release/index.html"),
            bundle(extra="../escape"),
            bundle(extra=link),
        ):
            with self.assertRaises(ValueError):
                install.stage(self.root, digest, data)
            self.assertEqual(list(self.root.iterdir()), [])

    @patch.object(install, "restart")
    def test_failed_upgrade_restores_previous_pair(self, restart):
        old, first = bundle()
        new, second = bundle(extra="dist/release/extra.js")
        install.stage(self.root, old, first)
        install.stage(self.root, new, second)
        install.activate(self.root, old, 8089)
        restart.side_effect = [ValueError("bad health"), None]
        with self.assertRaisesRegex(ValueError, "bad health"):
            install.activate(self.root, new, 8089)
        self.assertEqual(os.readlink(self.root / "current"), old)
        self.assertEqual(restart.call_args_list, [call(8089)] * 3)

    @patch.object(install.subprocess, "run")
    def test_failed_first_boot_removes_link_and_stops_unit(self, run):
        digest, data = bundle()
        install.stage(self.root, digest, data)
        with patch.object(install, "restart", side_effect=OSError("failed")):
            with self.assertRaises(OSError):
                install.activate(self.root, digest, 8089)
        self.assertFalse((self.root / "current").is_symlink())
        run.assert_called_once_with(
            ["systemctl", "stop", "aseancity.service"], check=True
        )
