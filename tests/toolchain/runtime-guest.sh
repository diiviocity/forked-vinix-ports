#!/bin/sh
# Exercise the installed shared runtimes before building the native compiler.
set -eu
export PATH=/bin:/usr/bin:/sbin:/usr/sbin
trap '/sbin/poweroff -f' EXIT
cd /usr/share/vinix-toolchain-test
./exceptions
./parallel
echo 'VPAC FIXTURE GUEST PASS'
