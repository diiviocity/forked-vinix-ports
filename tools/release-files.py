"""Compare published Vinix files to the exact package versions in release-closure's TSV."""

import argparse
import base64
import csv
import gzip
import hashlib
import os
import posixpath
import subprocess
import tarfile
from collections import Counter, defaultdict
from pathlib import Path


def path_name(name):
    path = posixpath.normpath(name)
    if path.startswith("/") or path == ".." or path.startswith("../"):
        raise ValueError(f"path outside archive: {name}")
    return path


def hashes(stream):
    sha256, sha1 = hashlib.sha256(), hashlib.sha1()
    while block := stream.read(1024 * 1024):
        sha256.update(block)
        sha1.update(block)
    return sha256.hexdigest(), sha1.hexdigest()


def archive_members(path, *, apk=False):
    entries = {}
    links = {}
    # APK v2 has concatenated gzip signature, control, and data members.
    with gzip.open(path, "rb") as stream, tarfile.open(fileobj=stream, mode="r|", ignore_zeros=apk) as archive:
        for member in archive:
            name = path_name(member.name)
            if apk and name.startswith(".") and "/" not in name:
                continue
            if member.isfile():
                entries[name] = ("file", *hashes(archive.extractfile(member)))
            elif member.issym():
                target = member.linkname
                entries[name] = ("symlink", target, hashlib.sha1(os.fsencode(target)).hexdigest())
            elif member.islnk():
                links[name] = path_name(member.linkname)
    for name, target in links.items():
        visited = {name}
        while target in links:
            if target in visited:
                raise ValueError(f"cyclic hard link in {path}: {name}")
            visited.add(target)
            target = links[target]
        entries[name] = entries[target]
    return entries


def miniroot_members(installed):
    packages = {}
    for record in installed.read_text().strip().split("\n\n"):
        files = {}
        fields = {}
        for line in record.splitlines():
            key, value = line.split(":", 1)
            if key == "F":
                directory = value
            elif key == "R":
                path = path_name(posixpath.join(directory, value))
                files[path] = None
            elif key == "Z" and value.startswith("Q1"):
                files[path] = base64.b64decode(value[2:], validate=True).hex()
            elif key in {"P", "V"}:
                fields[key] = value
        packages[fields["P"], fields["V"]] = files
    return packages


def cached_apk(row, cache):
    repo = row["repository"]
    branch = repo if repo.startswith("v3.") else "v3.21/" + repo
    relative = f'{branch}/{row["arch"]}/{row["binary"]}-{row["version"]}.apk'
    path = cache / relative
    if not path.is_file():
        path.parent.mkdir(parents=True, exist_ok=True)
        partial = path.with_suffix(".partial")
        url = "https://dl-cdn.alpinelinux.org/alpine/" + relative
        subprocess.run(["curl", "-fsSL", "--retry", "2", "--connect-timeout", "15",
                        "--max-time", "180", "-o", partial, url], check=True)
        partial.replace(path)
    return path


def resolved_member(files, name):
    seen = set()
    while name in files:
        if name in seen:
            return None
        seen.add(name)
        entry = files[name]
        if entry[0] != "symlink":
            return entry
        link = entry[1]
        name = posixpath.normpath(posixpath.join("/", posixpath.dirname(name), link)).lstrip("/")
    return None


def compare(args):
    args.output.mkdir(parents=True, exist_ok=True)
    published = {part: archive_members(archive) for part, archive in
                 [("image", args.initramfs), ("sidecar", args.sidecar)]}
    relocated = defaultdict(list)
    for part, entries in published.items():
        for name, (kind, content, _) in entries.items():
            if kind == "file" and ".so" in posixpath.basename(name):
                relocated[posixpath.basename(name), content].append((part, name))
    base = miniroot_members(args.installed)
    with args.inventory.open() as inventory:
        rows = list(csv.DictReader(inventory, delimiter="\t"))
    errors = 0
    with (args.output / "package-files.tsv").open("x") as detail, (args.output / "packages.tsv").open("x") as summary:
        matches = csv.writer(detail, delimiter="\t", lineterminator="\n")
        totals = csv.writer(summary, delimiter="\t", lineterminator="\n")
        matches.writerow(["binary", "version", "repository", "layer", "candidate_path", "published_path", "comparison"])
        totals.writerow(["binary", "version", "origin", "repository", "profiles", "input_sha256",
                         "input_files", "exact", "materialized_link", "relocated_library", "different", "unavailable"])
        for row in rows:
            name, version, repo = (row[key] for key in ("binary", "version", "repository"))
            counts = Counter()
            source = args.installed
            files = {}
            digest = ""
            try:
                if repo == "minirootfs":
                    files = base[name, version]
                else:
                    source = cached_apk(row, args.cache)
                    files = archive_members(source, apk=True)
                with source.open("rb") as stream:
                    digest = hashlib.file_digest(stream, "sha256").hexdigest()
            except (OSError, subprocess.CalledProcessError, tarfile.TarError, EOFError, KeyError) as exc:
                print(f"{name} {version}: {exc}", flush=True)
                counts["unavailable"] = 1
                errors += 1
            for path, candidate in files.items():
                for part, members in published.items():
                    if path not in members:
                        continue
                    member = members[path]
                    exact = candidate == member[2] if repo == "minirootfs" else candidate == member
                    status = "exact" if exact else "different"
                    if not exact and repo != "minirootfs" and candidate[0] == "symlink" and member[0] == "file":
                        if resolved_member(files, path) == member:
                            status = "materialized_link"
                    matches.writerow([name, version, repo, part, path, path, status])
                    counts[status] += 1
                if repo != "minirootfs" and candidate[0] == "file":
                    for part, shipped in relocated.get((posixpath.basename(path), candidate[1]), []):
                        if path != shipped:
                            matches.writerow([name, version, repo, part, path, shipped, "relocated_library"])
                            counts["relocated_library"] += 1
            totals.writerow([name, version, row["source"], repo, row["profiles"], digest, len(files),
                             *[counts[k] for k in ("exact", "materialized_link", "relocated_library", "different", "unavailable")]])
            summary.flush()
            detail.flush()
    return int(errors != 0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for argument in ("inventory", "installed", "initramfs", "sidecar", "cache", "output"):
        parser.add_argument(argument, type=Path)
    raise SystemExit(compare(parser.parse_args()))
