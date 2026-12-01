#!/usr/bin/env bash
set -euo pipefail

[[ "$(uname -m)" == "$VPAC_TARGET_ARCH" ]]
cd "$GITHUB_WORKSPACE"
work="$(mktemp -d "$RUNNER_TEMP/busybox-build.XXXXXX")"
mkdir -p "$work/bin" "$work/modules" "$work/manifests"
export PATH="$work/bin:$work/v:$PATH"

tar -C "$work" --zstd -xf "$RUNNER_TEMP/busybox-host-sources.tar.zst"
patch --batch --fuzz=0 -p1 -d "$work/vpac" -i "$PWD/ports/vpac/vinix-packager.patch"
patch --batch --fuzz=0 -p1 -d "$work/modules/nspkg" -i "$PWD/ports/vpac/vinix-landlock.patch"
make -C "$work/v" local=1 CC=gcc 'VFLAGS=-cc gcc'
v -cc gcc -no-parallel -gc boehm -d dynamic_boehm -d nspkg_libcurl \
  -path "$work/vpac|$work/modules|$work/modules/vile|@vlib|@vmodules" \
  -o "$work/bin/vpac" "$work/vpac/src"
v -cc gcc -gc none -o "$work/bin/vinix-cc" tools/vinix-cc.v
v -cc gcc -gc none -o "$work/bin/vinix-run" tools/vinix-run.v
v -cc gcc -gc none -o "$work/bin/feed" tests/feed.v
v -cc gcc -gc none -o "$work/bin/archive-pages" tests/archive-pages.v

declare -A archives
build_package() {
  local name="$1" manifest="$work/manifests/$1"
  local -a packages
  vpac --native-build "$PWD/ports/$name/PKGBUILD.vile" "$manifest"
  mapfile -t packages < "$manifest"
  if [[ "${#packages[@]}" != 1 || ! -f "${packages[0]}" ]]; then
    printf 'Expected one archive for %s\n' "$name" >&2
    return 1
  fi
  archives["$name"]="${packages[0]}"
}

install_sdk() {
  local stage="$1" name
  shift
  local -a packages=()
  for name in "$@"; do
    packages+=("${archives[$name]}")
  done

  feed publish "$work/keys" "$work/feed-$stage" "$VPAC_TARGET_ARCH" "${packages[@]}"
  feed install "$work/keys" "$work/feed-$stage" "$VPAC_TARGET_ARCH" "$work/sdk-$stage" --fakeroot "$@"
  export VPAC_MAKEPKG_ROOT="$work/sdk-$stage/root"
  export VPAC_MAKEPKG_DB="$work/sdk-$stage/db"
}

# The temporary SDK repositories have their own throwaway test key.
feed keys "$work/keys"
base=(musl linux-headers ca-certificates-bundle)
for name in "${base[@]}"; do
  build_package "$name"
done
install_sdk base "${base[@]}"
build_package openssl
install_sdk tls "${base[@]}" openssl
build_package ssl-client
install_sdk busybox "${base[@]}" openssl ssl-client
build_package busybox
archive-pages "$VPAC_TARGET_ARCH" "${archives[busybox]}"

mkdir "$RUNNER_TEMP/busybox-package"
output="$RUNNER_TEMP/busybox-package"
cp -- "${archives[busybox]}" "$output/"
cd "$output"
sha256sum -- "$(basename -- "${archives[busybox]}")" > SHA256SUMS
