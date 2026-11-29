"""Verify rejection and rollback in disposable copies of a signed vpac test feed."""
import argparse
import base64
import csv
import io
import re
import shutil
import subprocess
import tarfile
from pathlib import Path


def replace_package_signature(db, package, signature):
    result = io.BytesIO()
    changed = 0
    with tarfile.open(db, "r:gz") as old, tarfile.open(fileobj=result, mode="w:gz") as new:
        for entry in old:
            if not entry.isfile():
                new.addfile(entry)
                continue
            body = old.extractfile(entry).read()
            if entry.name.endswith("/desc") and b"%NAME%\n" + package.encode() + b"\n" in body:
                body, count = re.subn(b"(%PGPSIG%\n)[^\n]+", lambda m: m.group(1) + base64.b64encode(signature), body)
                changed += count
            entry.size = len(body)
            new.addfile(entry, io.BytesIO(body))
    if changed != 1:
        raise ValueError("expected exactly one embedded package signature")
    db.write_bytes(result.getvalue())


def run(args):
    args.work.mkdir()
    with (args.repo / "packages.tsv").open() as index:
        packages = {row["name"]: row["archive"] for row in csv.DictReader(index, delimiter="\t")}
    archive = packages[args.package]
    donor = next(filename for name, filename in packages.items() if name != args.package)
    for case in ["control", "database-signature", "package-bytes", "package-signature"]:
        repo = args.work / case
        # Materialize index aliases so every mutation stays in this copy.
        shutil.copytree(args.repo, repo)
        directory = repo / args.arch
        db = directory / "vinix.db"
        db_sig = directory / "vinix.db.sig"
        if case == "database-signature":
            db_sig.write_bytes((directory / "vinix.files.sig").read_bytes())
        elif case == "package-bytes":
            with (directory / archive).open("r+b") as stream:
                stream.seek(-1, 2)
                last = stream.read(1)[0]
                stream.seek(-1, 2)
                stream.write(bytes([last ^ 1]))
        elif case == "package-signature":
            signature = (directory / (donor + ".sig")).read_bytes()
            (directory / (archive + ".sig")).write_bytes(signature)
            replace_package_signature(db, args.package, signature)
            signer = (args.keys / "signer.fingerprint").read_text().strip()
            signed = subprocess.check_output(["gpg", "--homedir", args.keys / "signing", "--batch",
                                              "--local-user", signer, "--output", "-", "--detach-sign", db])
            db_sig.write_bytes(signed)
            subprocess.run(["gpg", "--homedir", args.keys / "verify", "--batch", "--verify", db_sig, db],
                           check=True, capture_output=True)
        client = args.work / (case + "-client")
        result = subprocess.run(["feed", "install", args.keys, repo, args.arch, client,
                                 "--fakeroot", args.package], capture_output=True, text=True)
        log = result.stdout + result.stderr
        (args.work / (case + ".log")).write_text(log)
        records = [item for item in (client / "db/local").iterdir() if item.is_dir()]
        if case == "control":
            if result.returncode or not records:
                raise RuntimeError("pristine feed failed; see control.log")
        else:
            if result.returncode == 0 or records or any((client / "root").iterdir()):
                raise RuntimeError(f"{case} transaction did not reject cleanly")
            if not re.search(r"(invalid|corrupt|checksum mismatch|missing signature|bad signature)", log, flags=re.I):
                raise RuntimeError(f"{case} failed without an integrity diagnostic; see its log")
        print(case, "passed", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for item in ["keys", "repo", "work"]:
        parser.add_argument(item, type=lambda path: Path(path).resolve())
    parser.add_argument("arch", choices=["x86_64", "aarch64"])
    parser.add_argument("package", help="package with no dependencies from a feed that also contains a second package")
    run(parser.parse_args())
