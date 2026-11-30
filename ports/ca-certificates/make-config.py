"""Write update-ca-certificates' default trust selections from the matching Vinix bundle."""
from pathlib import Path
import os

certs = Path(os.environ["VPAC_MAKEPKG_ROOT"]) / "usr/share/ca-certificates"
files = sorted(path.relative_to(certs).as_posix() for path in (certs / "mozilla").glob("*.crt"))
if "mozilla/ISRG_Root_X1.crt" not in files:
    raise SystemExit("missing packaged Mozilla authorities")
Path("ca-certificates.conf").write_text("\n".join(files) + "\n")
