"""Order Vinix packages by the dependencies in a signed feed or a native ports tree."""
import argparse
import csv
import hashlib
import os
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


def feed_records(directory, arch):
    with (directory / "packages.tsv").open() as stream:
        for row in csv.DictReader(stream, delimiter="\t"):
            yield row["name"], metadata(directory / arch / row["archive"], row, arch)


def recipe_records(args):
    reader = Path(__file__).resolve().with_name("recipe-metadata.vile")
    recipes = sorted(args.source.glob("*/PKGBUILD.vile")) + args.extra_recipe
    aliases = {"depends": "depend", "makedepends": "makedepend", "checkdepends": "checkdepend"}
    for recipe in recipes:
        env = {**os.environ, "VINIX_RECIPE": str(recipe.resolve()), "VPAC_TARGET_ARCH": args.arch}
        result = subprocess.run(["vpac", "--recipe-run", reader, "check"], env=env,
                                text=True, capture_output=True)
        if result.returncode:
            raise ValueError(f"{recipe}: vpac could not read the metadata:\n{result.stderr}{result.stdout}")
        info = defaultdict(list)
        for line in result.stdout.splitlines():
            key, value = line.split("\t")
            info[aliases.get(key, key)].append(value)
        if not info["arch"] or not info["pkgname"]:
            raise ValueError(f"missing architecture or package name in {recipe}")
        if args.arch not in info["arch"] and "any" not in info["arch"]:
            continue
        version, = info["pkgver"]
        release, = info["pkgrel"]
        epoch, = info.get("epoch", ["0"])
        info["pkgver"] = [(epoch + ":" if epoch != "0" else "") + version + "-" + release]
        info["source_recipe"] = [recipe.parent.name]
        for name in info["pkgname"]:
            yield name, info


def plan(args):
    providers = defaultdict(list)
    packages = {}
    records = recipe_records(args) if args.recipes else feed_records(args.source, args.arch)
    for name, info in records:
        if name in packages:
            raise ValueError(f"duplicate package {name}")
        packages[name] = info
        providers[name].append((name, info["pkgver"][0]))
        for provide in info["provides"]:
            alias, operator, version = requirement(provide)
            if operator not in (None, "="):
                raise ValueError(f"invalid provides expression {provide!r}")
            providers[alias].append((name, version))
    if not packages:
        raise ValueError("no target packages")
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
        columns = ["stage", "package", "version", "depends_on", "unresolved_packages"]
        table.writerow(columns + (["source_recipe"] if args.recipes else []))
        for name in sorted(packages, key=lambda n: (stages.get(n, level), n)):
            fields = [stages.get(name, "pending"), name, packages[name]["pkgver"][0],
                      ",".join(sorted(needs[name])), ",".join(sorted(needs[name] & remaining))]
            table.writerow(fields + (packages[name]["source_recipe"] if args.recipes else []))
    print(f"{args.arch}: ordered {len(stages)} of {len(packages)} packages in {level} stages")
    if remaining:
        raise SystemExit(f"unresolved providers or cycles: {', '.join(sorted(remaining))}; see edges.tsv")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=("x86_64", "aarch64"))
    parser.add_argument("source", type=Path, help="published feed, or a recipe directory such as ports/ with --recipes")
    parser.add_argument("output", type=Path)
    parser.add_argument("--recipes", action="store_true", help="read native Vile recipes using vpac")
    parser.add_argument("--extra-recipe", type=Path, default=[], action="append",
                        help="include an externally prepared recipe such as vinix-keyring")
    args = parser.parse_args()
    if args.extra_recipe and not args.recipes:
        parser.error("--extra-recipe requires --recipes")
    plan(args)
