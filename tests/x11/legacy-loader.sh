#!/bin/sh
set -eu
trap '/sbin/poweroff -f' EXIT
test "$(uname -o)" = Vinix
unset LD_LIBRARY_PATH
/vinix-legacy-loader
echo 'VPAC FIXTURE GUEST PASS'
