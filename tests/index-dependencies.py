"""Trace the X11 APK index dependencies to their requesters and released ELF consumers."""
import argparse
import csv
import re
from collections import defaultdict
from pathlib import Path


def rows(path):
    with path.open() as source:
        return list(csv.DictReader(source, delimiter="\t"))


def depname(dependency):
    return re.split(r"[<>=~]", dependency, maxsplit=1)[0]


def report(args):
    inputs = [row for row in rows(args.inventory / "all.tsv")
              if row["repository"] in ("main", "community")]
    arch, = {row["arch"] for row in inputs}
    selected = {(row["repository"], row["binary"], row["version"]) for row in inputs}
    packages = {}
    requesters = defaultdict(set)
    for repo in ("main", "community"):
        for record in (args.inventory / (repo + ".APKINDEX")).read_text().strip().split("\n\n"):
            fields = dict(line.split(":", 1) for line in record.splitlines())
            key = (repo, fields["P"], fields["V"])
            if key in selected:
                if key in packages or fields["A"] not in (arch, "noarch"):
                    raise ValueError(f"ambiguous or foreign index record for {key}")
                packages[key] = {depname(value) for value in fields.get("p", "").split()}
                for value in fields.get("D", "").split():
                    requesters[depname(value)].add(fields["P"])
    if selected != packages.keys():
        raise ValueError(f"input rows missing from APKINDEX: {selected - packages.keys()}")

    consumers = defaultdict(set)
    for layer, path in (("image", args.image_needed), ("x11", args.x11_needed)):
        for row in rows(path):
            for soname in filter(None, row["needed"].split(",")):
                consumers[soname].add(layer + "/" + row["release_path"])
    with args.output.open("x") as out:
        writer = csv.writer(out, delimiter="\t", lineterminator="\n")
        writer.writerow(("package", "origin", "profiles", "provided_sonames",
                         "index_requesters", "release_elf_consumers"))
        for row in inputs:
            name = row["binary"]
            provided = packages[row["repository"], name, row["version"]]
            sonames = sorted(s[3:] for s in provided if s.startswith("so:"))
            # One binary may provide a package alias, a SONAME and a command.
            parents = {parent for key in provided | {name} for parent in requesters[key] if parent != name}
            elfs = {path for soname in sonames for path in consumers[soname]}
            writer.writerow((name, row["source"], row["profiles"], ",".join(sonames),
                             ",".join(sorted(parents)), ",".join(sorted(elfs))))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("inventory", "image_needed", "x11_needed", "output"):
        parser.add_argument(arg, type=Path)
    report(parser.parse_args())
