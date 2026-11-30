#!/bin/sh
set -eu
export PATH=/bin:/usr/bin:/sbin:/usr/sbin LC_ALL=C HOME=/tmp GNUPGHOME=/tmp/pgp
phase=keyring
finish() {
    status=$?
    if [ "$status" -ne 0 ]; then echo "VPAC SIGNATURE FAIL at $phase with status $status"; fi
    /sbin/poweroff -f
}
trap finish EXIT
test "$(uname -o)" = Vinix
cd /signature-fixture
mkdir -p -m 700 "$GNUPGHOME"
ring=/usr/share/vpac/keyrings/vinix.gpg
fingerprint=$(cat /usr/share/vpac/keyrings/vinix.fingerprint)
gpg --no-options --batch --import "$ring"
phase=good-signature
gpgv --keyring "$ring" --status-fd 1 index.sig index >"$HOME/valid"
grep -F "[GNUPG:] VALIDSIG $fingerprint " "$HOME/valid"
./verify-index valid index.sig index "$fingerprint"
phase=damaged-index
cp index "$HOME/damaged"
printf '\nmodified\n' >>"$HOME/damaged"
if gpgv --keyring "$ring" --status-fd 1 index.sig "$HOME/damaged" >"$HOME/bad"; then exit 1; fi
grep -F "[GNUPG:] BADSIG " "$HOME/bad"
./verify-index damaged index.sig "$HOME/damaged" "$fingerprint"
echo 'VPAC FIXTURE GUEST PASS'
