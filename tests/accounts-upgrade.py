"""Upgrade a signed Vinix account seed over locally edited, locked test accounts."""
import argparse
from pathlib import Path
import stat
import subprocess


def command(*args):
    subprocess.run(args, check=True)


def test(args):
    args.work.mkdir()
    old_feed = args.work / "old-feed"
    new_feed = args.work / "new-feed"
    command("feed", "publish", args.keys, old_feed, args.arch, args.old_package)
    command("feed", "publish", args.keys, new_feed, args.arch, args.new_package)
    client = args.work / "client"
    command("feed", "install", args.keys, old_feed, args.arch, client, "--fakeroot", "vinix-accounts")
    etc = client / "root/etc"
    edited = {}
    for name, entry in [("passwd", "fixture:x:45000:45000:Test:/nonexistent:/bin/false"),
                        ("group", "fixture:x:45000:"), ("shadow", "fixture:!:0:0:99999:7:::")]:
        path = etc / name
        with path.open("a") as output:
            output.write(entry + "\n")
        edited[name] = path.read_bytes()
    config = (client / "config.vile").read_text()
    if config.count("/old-feed/") != 1:
        raise ValueError("expected exactly one initial feed in client configuration")
    upgrade_config = client / "upgrade.vile"
    upgrade_config.write_text(config.replace("/old-feed/", "/new-feed/"))
    command("fakeroot", "--", "vpac", "--config", upgrade_config, "u", "--sync", "--noconfirm")
    for name, value in edited.items():
        if (etc / name).read_bytes() != value:
            raise RuntimeError(f"local {name} entries changed on upgrade")
    if stat.S_IMODE((etc / "shadow").stat().st_mode) != 0o600:
        raise RuntimeError("installed shadow permissions changed")
    defaults = {
        "passwd": "nobody:x:65534:65534:Unprivileged user:/nonexistent:/bin/false",
        "group": "nobody:x:65534:",
        "shadow": "nobody:*:0:0:99999:7:::",
    }
    for name, entry in defaults.items():
        if entry not in (etc / (name + ".pacnew")).read_text().splitlines():
            raise RuntimeError(f"new {name} default was not preserved for review")
    if stat.S_IMODE((etc / "shadow.pacnew").stat().st_mode) != 0o600:
        raise RuntimeError("new shadow defaults are not private")
    db = client / "db/local"
    if not (db / "vinix-accounts-0.1.0-2").is_dir() or (db / "vinix-accounts-0.1.0-1").exists():
        raise RuntimeError("account seed version did not upgrade")
    print("Account seed upgrade preserved local passwd, group and private shadow with the new defaults.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("old_package", "new_package", "keys", "work"):
        parser.add_argument(name, type=lambda path: Path(path).resolve())
    parser.add_argument("arch", choices=["x86_64", "aarch64"])
    test(parser.parse_args())
