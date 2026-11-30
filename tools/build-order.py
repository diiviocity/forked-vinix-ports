"""Order a Vinix feed's target packages by their recorded build, check and runtime inputs."""
import argparse
import csv
import hashlib
import re
import subprocess
from collections import defaultdict
from pathlib import Path


def metadata(path, expected, arch):
    if Path(path.name).name != expected["archive"] or "/" in expected["archive"]:
        raise ValueError(f"invalid archive name {expected['archive']}")
    with path.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != expected["sha256"]:
            raise ValueError(f"checksum mismatch for {path}")
    raw = subprocess.check_output(["bsdtar", "-xOf", path, ".PKGINFO"], text=True)
    values = defaultdict(list)
    for line in raw.splitlines():
        if " = " in line:
            key, value = line.split(" = ", 1)
            values[key].append(value)
    if (values["pkgname"] != [expected["name"]] or values["pkgver"] != [expected["version"]] or
            values["arch"] not in (["any"], [arch])):
        raise ValueError(f"invalid metadata for {path}")
    return values


def requirement(text):
    match = re.fullmatch(r"([^<>=\s]+)(?:(>=|<=|=|<|>)([^<>=\s]+))?", text)
    if not match:
        raise ValueError(f"invalid dependency expression {text!r}")
    return match.groups()


def satisfies(version, operator, requested):
    if not operator:
        return True
    if version is None:
        return False
    result = int(subprocess.check_output(["vercmp", version, requested], text=True))
    return {"=": result == 0, ">=": result >= 0, "<=": result <= 0,
            ">": result > 0, "<": result < 0}[operator]


def plan(args):
    providers = defaultdict(list)
    packages = {}
    with (args.feed / "packages.tsv").open() as stream:
        for row in csv.DictReader(stream, delimiter="\t"):
            name = row["name"]
            if name in packages:
                raise ValueError(f"duplicate package {name}")
            info = metadata(args.feed / args.arch / row["archive"], row, args.arch)
            packages[name] = info
            providers[name].append((name, row["version"]))
            for provide in info["provides"]:
                alias, operator, version = requirement(provide)
                if operator not in (None, "="):
                    raise ValueError(f"invalid provides expression {provide!r}")
                providers[alias].append((name, version))
    if not packages:
        raise ValueError("empty feed")
    edges = []
    needs = {name: set() for name in packages}
    waiting = set()
    for name, info in packages.items():
        for kind in ("depend", "makedepend", "checkdepend"):
            for spec in info[kind]:
                dependency, operator, requested = requirement(spec)
                choices = {pkg for pkg, ver in providers[dependency] if satisfies(ver, operator, requested)}
                if dependency in choices:
                    choices = {dependency}
                if len(choices) == 1:
                    provider, = choices
                    if provider != name:
                        needs[name].add(provider)
                else:
                    waiting.add(name)
                    provider = "missing" if not choices else "choose:" + ",".join(sorted(choices))
                edges.append((name, kind, spec, provider))
    stages = {}
    remaining = set(packages)
    level = 0
    while ready := {n for n in remaining - waiting if needs[n] <= stages.keys()}:
        for name in ready:
            stages[name] = level
        remaining -= ready
        level += 1
    args.output.mkdir()
    with (args.output / "edges.tsv").open("x") as stream:
        table = csv.writer(stream, delimiter="\t", lineterminator="\n")
        table.writerow(["package", "kind", "requirement", "selected_provider"])
        table.writerows(sorted(edges))
    with (args.output / "order.tsv").open("x") as stream:
        table = csv.writer(stream, delimiter="\t", lineterminator="\n")
        table.writerow(["stage", "package", "version", "depends_on", "unresolved_packages"])
        for name in sorted(packages, key=lambda n: (stages.get(n, level), n)):
            table.writerow([stages.get(name, "pending"), name, packages[name]["pkgver"][0],
                            ",".join(sorted(needs[name])), ",".join(sorted(needs[name] & remaining))])
    print(f"{args.arch}: ordered {len(stages)} of {len(packages)} packages in {level} stages")
    if remaining:
        raise SystemExit(f"unresolved providers or cycles: {', '.join(sorted(remaining))}; see edges.tsv")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=("x86_64", "aarch64"))
    parser.add_argument("feed", type=Path)
    parser.add_argument("output", type=Path)
    plan(parser.parse_args())
