"""Match a Vinix source plan to receipted native package archives."""

import argparse
from collections import Counter, defaultdict
import csv
import hashlib
from pathlib import Path
import re
import subprocess


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def records(path):
    with path.open() as stream:
        return list(csv.DictReader(stream, delimiter="\t"))


def archives(pool, arch):
    if pool.suffix == ".tsv":
        for row in records(pool):
            filename = row["archive"]
            if row["arch"] in (arch, "any") and Path(filename).name == filename:
                yield pool.parent / arch / filename, row["sha256"]
        return
    for receipt in sorted(pool.glob("*.sha256")) if pool.is_dir() else [pool]:
        for line in receipt.read_text().splitlines():
            fields = line.split(maxsplit=1)
            if len(fields) != 2 or not re.fullmatch("[a-f0-9]{64}", fields[0]):
                continue
            checksum, filename = fields
            filename = filename.lstrip("*")
            if filename.endswith(".pkg.tar.zst") and Path(filename).name == filename:
                yield receipt.parent / filename, checksum


def package_field(archive, metadata):
    body = subprocess.check_output(["bsdtar", "-xOf", archive, metadata],
                                   stderr=subprocess.DEVNULL, text=True)
    return dict(line.split(" = ", 1) for line in body.splitlines() if " = " in line)


def verify(archive, checksum, name, version, arch, recipe_hash):
    if not archive.is_file():
        return "archive-missing"
    try:
        if digest(archive) != checksum:
            return "checksum-mismatch"
        pkg = package_field(archive, ".PKGINFO")
        if (pkg.get("pkgname") != name or pkg.get("pkgver") != version
                or pkg.get("arch") not in (arch, "any")
                or archive.name != f"{name}-{version}-{pkg['arch']}.pkg.tar.zst"):
            return "package-metadata-mismatch"
        info = package_field(archive, ".BUILDINFO")
    except (OSError, subprocess.CalledProcessError, UnicodeError):
        return "unreadable-archive"
    if info.get("pkgbuild_sha256sum") != recipe_hash:
        return "recipe-mismatch"
    return "verified"


def report(args):
    packages = records(args.order)
    variants = (args.arch, "any")
    paths = defaultdict(set)
    for pool in args.pools:
        for archive, checksum in archives(pool, args.arch):
            paths[archive.name].add((archive, checksum))
    override = {path.parent.name: path for path in args.extra_recipe}
    args.output.mkdir()
    results = {}
    with (args.output / "candidates.tsv").open("x") as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n")
        writer.writerow(["package", "archive", "sha256", "result"])
        for row in packages:
            name, version = row["package"], row["version"]
            source = row["source_recipe"]
            recipe = override.get(source, args.recipes / source / "PKGBUILD.vile")
            if not recipe.is_file():
                results[name] = "missing-recipe", "", "", ""
                continue
            recipe_hash = digest(recipe)
            valid = {}
            rejected = set()
            for machine in variants:
                for archive, checksum in sorted(paths[f"{name}-{version}-{machine}.pkg.tar.zst"]):
                    result = verify(archive, checksum, name, version, args.arch, recipe_hash)
                    writer.writerow([name, archive, checksum, result])
                    if result == "verified":
                        valid.setdefault(checksum, archive)
                    else:
                        rejected.add(result)
            if len(valid) == 1:
                checksum, archive = next(iter(valid.items()))
                results[name] = "verified", str(archive), checksum, recipe_hash
            elif valid:
                results[name] = "archive-conflict", "", "", recipe_hash
            else:
                status = ",".join(sorted(rejected)) if rejected else "missing-receipt"
                results[name] = status, "", "", recipe_hash
    with (args.output / "coverage.tsv").open("x") as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n")
        writer.writerow(["stage", "package", "version", "source_recipe", "status", "archive",
                         "archive_sha256", "recipe_sha256", "prerequisites_without_verified_archive"])
        for row in packages:
            name = row["package"]
            pending = [dep for dep in filter(None, row["depends_on"].split(","))
                       if results[dep][0] != "verified"]
            writer.writerow([row["stage"], name, row["version"], row["source_recipe"],
                             *results[name], ",".join(pending)])
    counts = Counter(result[0] for result in results.values())
    print(args.arch, *[f"{state}={count}" for state, count in sorted(counts.items())])
    return int(not packages or counts["verified"] != len(packages))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=("aarch64", "x86_64"))
    parser.add_argument("order", type=Path, help="architecture-specific order.tsv")
    parser.add_argument("recipes", type=Path, help="recipe directory used for the plan, such as ports/ or an exact snapshot")
    parser.add_argument("output", type=Path, help="new directory for the coverage reports")
    parser.add_argument("pools", type=Path, nargs="+",
                        help="archive receipt directories, individual receipts, or feed packages.tsv files")
    parser.add_argument("--extra-recipe", action="append", type=Path, default=[])
    raise SystemExit(report(parser.parse_args()))
