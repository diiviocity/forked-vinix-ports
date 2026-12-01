import gzip
import hashlib
import io
import os
from pathlib import Path
import runpy
import tarfile
import tempfile
import unittest


CHECKER = runpy.run_path(Path(__file__).resolve().parents[1] / "tools/check-iso-initramfs.py")


class EmbeddedInitramfs(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.prepared = Path(scratch.name) / "initramfs.tar"
        self.embedded = Path(scratch.name) / "initramfs.tar.gz"
        self.package = b"installed package payload\n"
        self.prepared.write_bytes(self.archive(self.package))
        self.checksum = hashlib.sha256(self.prepared.read_bytes()).hexdigest()
        self.identity = self.checksum[:16].encode()

    @staticmethod
    def archive(package, identity=None, extra=False):
        buffer = io.BytesIO()
        with tarfile.open(fileobj=buffer, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            files = [("./usr/bin/pkg", package)]
            if identity is not None:
                files.append(("./.vinix-image-id", identity + b"\n"))
            if extra:
                files.append(("./extra", b"extra file\n"))
            for name, data in files:
                entry = tarfile.TarInfo(name)
                entry.size = len(data)
                archive.addfile(entry, io.BytesIO(data))
        return buffer.getvalue()

    def write_embedded(self, *, changed=False, header=None, identity=None, extra=False):
        root = self.archive(b"changed package payload\n" if changed else self.package,
                            self.identity if identity is None else identity, extra)
        data = bytearray(gzip.compress(root, mtime=0))
        data[3] = 0x10
        data[10:10] = b"vinix-image-id=" + (self.identity if header is None else header) + b"\0"
        self.embedded.write_bytes(data)

    def test_exact_package_bytes_and_identity(self):
        self.write_embedded()
        self.assertEqual(CHECKER["check_payload"](self.prepared, self.embedded), self.checksum)

    def test_reads_gzip_from_a_pipe(self):
        self.write_embedded()
        read_fd, write_fd = os.pipe()
        with os.fdopen(read_fd, "rb") as reader:
            with os.fdopen(write_fd, "wb") as writer:
                writer.write(self.embedded.read_bytes())
            self.assertEqual(CHECKER["check_stream"](self.prepared, reader), self.checksum)

    def test_rejects_changed_payload_with_original_identity(self):
        self.write_embedded(changed=True)
        with self.assertRaisesRegex(ValueError, "differs from the prepared tar"):
            CHECKER["check_payload"](self.prepared, self.embedded)

    def test_rejects_bad_identity_and_added_tar_entry(self):
        for kwargs, error in (({"header": b"0" * 16}, "gzip header"),
                              ({"identity": b"0" * 16}, "ISO tar"),
                              ({"extra": True}, "missing tar end marker")):
            with self.subTest(kwargs=kwargs):
                self.write_embedded(**kwargs)
                with self.assertRaisesRegex(ValueError, error):
                    CHECKER["check_payload"](self.prepared, self.embedded)


if __name__ == "__main__":
    unittest.main()
