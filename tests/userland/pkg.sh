#!/bin/sh
set -eu
export PATH=/bin:/usr/bin:/sbin:/usr/sbin LC_ALL=C HOME=/root

phase=identity
finish() {
    status=$?
    if [ "$status" -ne 0 ]; then echo "PKG FIXTURE FAIL at $phase with status $status"; fi
    /sbin/poweroff -f
}
trap finish EXIT

test "$(uname -o)" = Vinix
test ! -e /sbin/apk
test ! -e /lib/apk/db/installed
vpac o /usr/bin/pkg | grep -q vinix-pkg
pkg list > /tmp/pkg-list
grep -Fxq vinix-pkg /tmp/pkg-list
pkg info musl > /tmp/pkg-info
grep -Eq '^name[[:space:]]+musl$' /tmp/pkg-info

phase=repository
pkg update
pkg search netbase > /tmp/pkg-search
grep -Fq netbase /tmp/pkg-search
test "$(pkg search --exact netbase)" = netbase
test -z "$(pkg search --exact net)"
if pkg search --eval '(exit 0)' > /tmp/pkg-invalid 2>&1; then exit 1; fi
grep -Fq 'pkg: invalid query --eval' /tmp/pkg-invalid

phase=install
test ! -e /etc/services
pkg install netbase
pkg list > /tmp/pkg-list
grep -Fxq netbase /tmp/pkg-list
vpac q -F validation local/netbase > /tmp/pkg-validation
grep -Eq '^validation[[:space:]]+signature$' /tmp/pkg-validation
vpac o /etc/services | grep -q netbase

phase=remove
pkg remove netbase
test ! -e /etc/services
pkg list > /tmp/pkg-list
if grep -Fxq netbase /tmp/pkg-list; then exit 1; fi
echo 'VPAC FIXTURE GUEST PASS'
