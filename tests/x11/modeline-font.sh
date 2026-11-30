#!/bin/sh
set -eu
export PATH=/bin:/usr/bin:/sbin:/usr/sbin
finish() {
    status=$?
    if [ "$status" -ne 0 ]; then echo 'Vinix modeline and bitmap font check failed'; fi
    /sbin/poweroff -f
}
trap finish EXIT
mkdir -p /tmp
cvt 640 480 60 >/tmp/modeline
grep -F 'Modeline "640x480_60.00"' /tmp/modeline
bdftopcf -t /cursor.bdf >/tmp/cursor.pcf
read -r expected filename </cursor.sha256
actual=$(sha256sum "$filename")
test "${actual%% *}" = "$expected"
echo "$actual"
echo 'Packaged cvt calculated a display mode and bdftopcf regenerated the release cursor font.'
echo 'VPAC FIXTURE GUEST PASS'
