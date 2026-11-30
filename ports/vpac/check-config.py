"""Exercise the target binary's bundled Vile resources and real installed database queries."""
import os
from pathlib import Path
import json
import subprocess
import tempfile

root = Path(os.environ["VPAC_MAKEPKG_ROOT"])
db = Path(os.environ["VPAC_MAKEPKG_DB"])
exe = Path("vpac-target").resolve()
with tempfile.TemporaryDirectory() as directory:
    work = Path(directory)
    # Debug V builds read Scheme files from the compiler checkout. Temporarily move
    # those build inputs so only a self-contained release executable can pass.
    moved = []
    try:
        for resource in (Path("vpac-src/src/config_objects.scm"), Path("modules/vile/scheme/goops_protocol.scm")):
            hidden = resource.with_suffix(".scm.hidden")
            resource.rename(hidden)
            moved.append((hidden, resource))
        contents = Path("config.vile").read_text()
        contents = contents.replace('path-root = "/"', "path-root = " + json.dumps(str(root) + "/"))
        contents = contents.replace('path-db = "/var/lib/vpac/"', "path-db = " + json.dumps(str(db) + "/"))
        config = work / "config.vile"
        config.write_text(contents)
        env = os.environ.copy()
        env.pop("V_RESOURCE_PATH", None)
        result = subprocess.check_output(["vinix-run", exe, "--config", config, "q", "-F",
                                          "name,version,validation", "local/musl"], env=env, text=True)
        fields = dict(line.split(None, 1) for line in result.splitlines() if len(line.split(None, 1)) == 2)
        if fields.get("name") != "musl" or fields.get("validation") != "signature":
            raise RuntimeError(f"target vpac did not query signed musl: {result!r}")
    finally:
        for hidden, resource in moved:
            hidden.rename(resource)
