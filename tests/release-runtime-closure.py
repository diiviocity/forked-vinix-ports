"""Compare a signed release feed and its cold clients with the source plan."""

import argparse
import csv
from importlib import import_module
from pathlib import Path
import sys


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
release_feed = import_module("release-feed")
package_fields = import_module("stage-image").package_fields


def index(rows, name_field):
    named = {}
    for row in rows:
        name = row[name_field]
        if name in named:
            raise ValueError(f"duplicate package record: {name}")
        named[name] = row
    return named


def check_client(path, expected):
    actual = index((package_fields(file.read_text()) for file in (path / "db/local").glob("*/desc")),
                   "NAME")
    missing = sorted(expected.keys() - actual.keys())
    extra = sorted(actual.keys() - expected.keys())
    changed = sorted(name for name in expected.keys() & actual.keys()
                     if expected[name]["version"] != actual[name]["VERSION"])
    if missing or extra or changed:
        raise ValueError(f"{path}: missing {missing}, extra {extra}, changed versions {changed}")


def check(args):
    packages = index(release_feed.records(args.coverage), "package")
    planned = index(release_feed.records(args.plan / "order.tsv"), "package")
    if packages.keys() != planned.keys() or not packages:
        raise ValueError("archive coverage does not match the source plan")
    for name, row in packages.items():
        if row["status"] != "verified" or row["version"] != planned[name]["version"]:
            raise ValueError(f"source plan has no verified archive for {name} {planned[name]['version']}")

    desktop_root = "vinix-release-desktop"
    x11_root = "vinix-release-x11"
    desktop = release_feed.runtime_packages(args.plan, args.coverage, [desktop_root])
    graphics = release_feed.runtime_packages(args.plan, args.coverage, [desktop_root, x11_root])
    feed = index(release_feed.records(args.feed), "name")
    missing = sorted(graphics.keys() - feed.keys())
    if missing:
        raise ValueError(f"signed seed omits runtime packages: {missing}")
    for name, row in feed.items():
        source = packages.get(name)
        if not source or (row["version"], row["archive"], row["sha256"]) != (
                source["version"], Path(source["archive"]).name, source["archive_sha256"]):
            raise ValueError(f"signed seed archive differs from verified coverage: {name}")
    check_client(args.desktop, desktop)
    check_client(args.graphics, graphics)

    with args.output.open("x", newline="") as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n")
        writer.writerow(("package", "version", "desktop", "desktop_x11", "signed_seed", "archive_sha256"))
        for name, row in sorted(packages.items()):
            writer.writerow((name, row["version"], int(name in desktop), int(name in graphics),
                             int(name in feed), row["archive_sha256"]))
    print(f"{len(packages)} verified outputs, {len(feed)} signed seed packages, "
          f"{len(desktop)} desktop packages, {len(graphics)} desktop and X11 packages")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("plan", "coverage", "feed", "desktop", "graphics", "output"):
        parser.add_argument(arg, type=Path)
    try:
        check(parser.parse_args())
    except (OSError, ValueError, KeyError) as error:
        parser.exit(1, f"{error}\n")
