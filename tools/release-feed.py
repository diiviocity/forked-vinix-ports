"""Publish a signed runtime closure from a verified release archive inventory."""

import argparse
from collections import defaultdict
import csv
import hashlib
from pathlib import Path
import subprocess


def records(file):
    with file.open() as stream:
        return list(csv.DictReader(stream, delimiter="\t"))


def runtime_packages(plan, coverage, roots):
    packages = {row["package"]: row for row in records(coverage)}
    edges = defaultdict(set)
    for row in records(plan / "edges.tsv"):
        if row["kind"] == "depend":
            edges[row["package"]].add(row["selected_provider"])
    selected = set()
    pending = list(roots)
    while pending:
        name = pending.pop()
        if name in selected:
            continue
        if name not in packages:
            raise ValueError(f"unknown package or unresolved runtime provider: {name}")
        selected.add(name)
        pending.extend(edges[name] - selected)
    return {name: packages[name] for name in sorted(selected)}


def publish(args):
    selected = runtime_packages(args.plan, args.coverage, args.roots)
    if args.dependencies_only:
        for name in set(args.roots):
            del selected[name]
    blocked = [f"{name} ({row['status']})" for name, row in selected.items()
               if row["status"] != "verified"]
    if blocked:
        raise ValueError(f"runtime closure has unverified archives: {', '.join(blocked)}")
    archives = []
    ordered = {row["package"]: row["version"] for row in records(args.plan / "order.tsv")}
    for name, row in selected.items():
        version = ordered[name]
        path = (args.workspace / row["archive"]).resolve(strict=True)
        if row["version"] != version or path.name not in (
                f"{name}-{version}-{args.arch}.pkg.tar.zst", f"{name}-{version}-any.pkg.tar.zst"):
            raise ValueError(f"{name}: archive differs from the release plan")
        with path.open("rb") as stream:
            actual = hashlib.file_digest(stream, "sha256").hexdigest()
        if actual != row["archive_sha256"]:
            raise ValueError(f"{name}: archive bytes changed after verification")
        archives.append(path)
    if not archives:
        raise ValueError("empty runtime closure")
    subprocess.run(["feed", "publish", args.keys, args.repo, args.arch, *archives], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=("x86_64", "aarch64"))
    parser.add_argument("workspace", type=Path, help="base directory for paths in the archive inventory")
    parser.add_argument("plan", type=Path, help="directory containing order.tsv and edges.tsv")
    parser.add_argument("coverage", type=Path, help="verified inventory produced by release-archives.py")
    parser.add_argument("keys", type=Path, help="feed signing state")
    parser.add_argument("repo", type=Path, help="new repository directory")
    parser.add_argument("roots", nargs="+", help="packages to install by name")
    parser.add_argument("--dependencies-only", action="store_true",
                        help="omit the named roots while preparing their signed build dependencies")
    publish(parser.parse_args())
