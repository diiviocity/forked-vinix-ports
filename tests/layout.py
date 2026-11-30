"""Verify Vinix filesystem policy and the network registries in a new vpac-installed root."""
import argparse
import os
import stat
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check(root):
    for path, mode in (("tmp", 0o1777), ("var/tmp", 0o1777), ("root", 0o700),
                       ("etc/shadow", 0o600), ("etc/passwd", 0o644), ("etc/group", 0o644)):
        require(stat.S_IMODE((root / path).lstat().st_mode) == mode, f"incorrect mode on {path}")
    for path in ("dev/pts", "dev/shm", "proc", "sys", "home", "run/lock", "var/lib", "etc/profile.d"):
        require(stat.S_ISDIR((root / path).lstat().st_mode), f"directory missing at {path}")
    for path, target in (("var/run", "../run"), ("var/lock", "../run/lock"), ("etc/mtab", "/proc/mounts")):
        require(os.readlink(root / path) == target, f"unexpected link at {path}")
    for path, field in (("etc/passwd", "root:x:0:0:root:/root:/bin/sh"),
                        ("etc/group", "root:x:0:"), ("etc/hostname", "vinix"), ("etc/shells", "/bin/sh")):
        require(field in (root / path).read_text().splitlines(), f"missing {field} in {path}")
    for path, expected in (("etc/services", {"domain": "53/udp", "ssh": "22/tcp"}),
                           ("etc/protocols", {"tcp": "6", "udp": "17"})):
        entries = {tuple(row[:2]) for line in (root / path).read_text().splitlines()
                   if len(row := line.split("#")[0].split()) >= 2}
        for entry in expected.items():
            require(entry in entries, f"missing {entry} in {path}")
    print("Vinix directories, modes, links, accounts and service/protocol registries passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    check(parser.parse_args().root)
