#!/bin/sh
# Exercise the release BusyBox applet and the installed TLS helper inside Vinix.
set -eu
export PATH=/bin:/usr/bin:/sbin:/usr/sbin HOME=/tmp LC_ALL=C
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY SSL_CERT_FILE SSL_CERT_DIR
phase=identity
server=
finish() {
    status=$?
    if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; fi
    if [ "$status" -ne 0 ]; then echo "VPAC WGET FAIL at $phase with status $status"; fi
    /sbin/poweroff -f
}
trap finish EXIT
test "$(uname -o)" = Vinix
test -x /usr/bin/ssl_client
mkdir -p /tmp/wget/empty
cd /tmp/wget
printf '\n127.0.0.1 vinix.test wrong.test\n' >>/etc/hosts
printf 'Signed Vinix networking packages\n' >body.txt
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 \
    -subj /CN=vinix.test -addext subjectAltName=DNS:vinix.test -keyout key.pem -out cert.pem
openssl s_server -accept 127.0.0.1:21443 -cert cert.pem -key key.pem -WWW >server.log 2>&1 &
server=$!

phase=trusted-peer
url=https://vinix.test:21443/body.txt
tries=0
until SSL_CERT_FILE="$PWD/cert.pem" SSL_CERT_DIR="$PWD/empty" \
        /bin/busybox wget -T 5 -O received "$url" >client.log 2>&1; do
    tries=$((tries + 1))
    if [ "$tries" -ge 5 ]; then cat client.log server.log; exit 1; fi
    sleep 1
done
cmp body.txt received

phase=untrusted-ca
if /bin/busybox wget -T 5 -O rejected "$url" >client.log 2>&1; then exit 1; fi
cat client.log
grep -Eiq 'certificate verify failed|certificate verification failed' client.log
test ! -s rejected

phase=system-store
mkdir -p /usr/local/share/ca-certificates
cp cert.pem /usr/local/share/ca-certificates/vinix-fixture.crt
update-ca-certificates
/bin/busybox wget -T 5 -O received "$url"
cmp body.txt received

phase=wrong-hostname
if /bin/busybox wget -T 5 -O wrong https://wrong.test:21443/body.txt >client.log 2>&1; then exit 1; fi
cat client.log
grep -Eiq 'hostname mismatch|certificate verify failed|certificate verification failed' client.log
test ! -s wrong
echo 'VPAC FIXTURE GUEST PASS'
