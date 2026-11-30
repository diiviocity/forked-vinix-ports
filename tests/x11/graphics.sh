#!/bin/sh
set -eu
export PATH=/bin:/usr/bin:/sbin:/usr/sbin HOME=/tmp
export DISPLAY=:71 XAUTHORITY=/tmp/vinix-glx.Xauthority LIBGL_ALWAYS_SOFTWARE=1
server=
phase=egl
finish() {
    status=$?
    if [ "$status" -ne 0 ]; then
        echo "Vinix graphics fixture failed at $phase"
        if [ -f /tmp/xvfb-glx.log ]; then cat /tmp/xvfb-glx.log; fi
    fi
    if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; fi
    /sbin/poweroff -f
}
trap finish EXIT

test "$(uname -o)" = Vinix
LIBGL_DRIVERS_PATH=/usr/lib/mesa24/dri /vinix-egl-check

phase=glx-server
export LIBGL_DRIVERS_PATH=/usr/lib/xorg/modules/dri
mkdir -p /tmp
xauth -q -f "$XAUTHORITY" add "$DISPLAY" MIT-MAGIC-COOKIE-1 0123456789abcdef0123456789abcdef
Xvfb-glx "$DISPLAY" -auth "$XAUTHORITY" -nolisten tcp -noreset -screen 0 128x128x24 \
    +extension GLX +iglx >/tmp/xvfb-glx.log 2>&1 &
server=$!
attempt=0
until xset q >/tmp/xset-glx.log 2>&1; do
    kill -0 "$server"
    attempt=$((attempt + 1))
    [ "$attempt" -lt 30 ]
    sleep 1
done

phase=glx-client
LIBGL_ALWAYS_INDIRECT=1 /vinix-glx-check
echo 'VPAC FIXTURE GUEST PASS'
