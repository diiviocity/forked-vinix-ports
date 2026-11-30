#!/bin/sh
set -eu
export PATH=/bin:/usr/bin:/sbin:/usr/sbin HOME=/root LC_ALL=C.UTF-8
trap '/sbin/poweroff -f' EXIT

test "$(uname -o)" = Vinix
test "$(btop --version)" = 'btop version: 1.4.0'
btop --help >/tmp/btop-help
grep -Fq -- '--version' /tmp/btop-help
test -s /usr/share/btop/themes/dracula.theme
test -s /usr/share/man/man1/btop.1
echo 'VPAC FIXTURE GUEST PASS'
