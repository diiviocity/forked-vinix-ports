"""Check that a desktop layer adds native files without replacing the vpac root."""
import csv
import hashlib
import io
import os
from pathlib import Path
import runpy
import tempfile
import unittest


install_native_layer = runpy.run_path(
    Path(__file__).resolve().parents[1] / "tools/stage-image.py"
)["install_native_layer"]


class NativeLayer(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name) / "root"
        self.source = Path(work.name) / "native"
        for tree in (self.root, self.source):
            (tree / "usr/bin").mkdir(parents=True)
        self.package_command = self.root / "usr/bin/pkg"
        self.package_command.write_bytes(b"package-owned command")

    def install(self, seed_roots=()):
        receipt = io.StringIO()
        install_native_layer(self.source, self.root, csv.writer(receipt, delimiter="\t"), seed_roots)
        receipt.seek(0)
        return list(csv.reader(receipt, delimiter="\t"))

    def test_preserves_package_files_and_records_added_native_files(self):
        program = self.source / "usr/bin/vinix-desktop"
        program.write_bytes(b"native desktop")
        program.chmod(0o755)
        (self.source / "usr/bin/vinix-system-information").symlink_to("vinix-desktop")

        rows = self.install()

        self.assertEqual(self.package_command.read_bytes(), b"package-owned command")
        self.assertEqual((self.root / "usr/bin/vinix-desktop").stat().st_mode & 0o777, 0o755)
        self.assertEqual(rows, [
            ["usr/bin/vinix-desktop", "file", "0755", hashlib.sha256(b"native desktop").hexdigest()],
            ["usr/bin/vinix-system-information", "link", "", "vinix-desktop"],
        ])

    def test_preserves_hard_links_inside_the_staged_root(self):
        program = self.source / "usr/bin/vinix-desktop"
        program.write_bytes(b"native desktop")
        program.chmod(0o755)
        fallback = "usr/libexec/vinix-desktop-system"
        (self.source / fallback).parent.mkdir()
        os.link(program, self.source / fallback)

        rows = self.install()

        installed = self.root / "usr/bin/vinix-desktop"
        self.assertTrue(installed.samefile(self.root / fallback))
        self.assertFalse(installed.samefile(program))
        self.assertEqual(rows[1], [fallback, *rows[0][1:]])

    def test_refuses_to_replace_a_package_owner(self):
        (self.source / "usr/bin/pkg").write_bytes(b"shadow")

        with self.assertRaisesRegex(ValueError, "shadows a staged path"):
            self.install()
        self.assertEqual(self.package_command.read_bytes(), b"package-owned command")

    def test_refuses_to_replace_a_package_owner_in_the_x11_seed_client(self):
        x11_root = self.source.with_name("graphics")
        (x11_root / "usr/bin").mkdir(parents=True)
        owner = x11_root / "usr/bin/Xvfb-glx"
        owner.write_bytes(b"packaged Xvfb")
        path = Path("usr/bin/Xvfb-glx")
        (self.source / path).symlink_to("vinix-desktop")

        with self.assertRaisesRegex(ValueError, "seed client's /usr/bin/Xvfb-glx"):
            self.install([x11_root])
        self.assertEqual(owner.read_bytes(), b"packaged Xvfb")
        self.assertFalse((self.root / path).is_symlink())

    def test_refuses_to_traverse_a_destination_symlink(self):
        (self.root / "usr/share").symlink_to("bin")
        (self.source / "usr/share").mkdir()
        (self.source / "usr/share/new-file").touch()

        with self.assertRaisesRegex(ValueError, "directory shadows a staged file"):
            self.install()
        self.assertFalse((self.root / "usr/bin/new-file").exists())

    def test_refuses_paths_that_bypass_image_metadata(self):
        (self.source / "var/lib/vpac").mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, "reserved path"):
            self.install()
        self.assertFalse((self.root / "var/lib/vpac").exists())

    def test_refuses_links_that_leave_the_image(self):
        (self.source / "usr/bin/vinix-desktop").symlink_to("../../../outside")
        with self.assertRaisesRegex(ValueError, "leaves the guest root"):
            self.install()
        self.assertFalse((self.root / "usr/bin/vinix-desktop").is_symlink())


if __name__ == "__main__":
    unittest.main()
