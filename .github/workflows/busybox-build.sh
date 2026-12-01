#!/usr/bin/env bash
set -euo pipefail

[[ "$(uname -m)" == "$VPAC_TARGET_ARCH" ]]
cd "$GITHUB_WORKSPACE"
work="$(mktemp -d "$RUNNER_TEMP/busybox-build.XXXXXX")"
mkdir -p "$work/bin" "$work/modules" "$work/manifests"
export PATH="$work/bin:$work/v:$PATH"

checkout() {
  local url="$1" revision="$2" directory="$3"
  git clone --quiet --no-checkout "$url" "$directory"
  git -C "$directory" checkout --quiet --detach "$revision"
}

# The vpac recipe pins its Vile, nspkg, and stutter sources together.
# Use the same pins and patches for this host-only copy of vpac.
checkout https://github.com/vlang/v.git 597b0f6a77448e73f7e0ac4d7d8047155b363695 "$work/v"
checkout https://github.com/vlang/vc.git 78ffb54ae0a6b3062ae3d7f90c793d6073e17e41 "$work/v/vc"
checkout https://git.vorelabs.dev/diviocity/vpac.git e7147c7fac0dc130fe03c7accf07c75a88188d3d "$work/vpac"
checkout https://gitly.divio.city/me/nspkg.git c01b0795d1db56c7bce2539b2c46b110637fdc1a "$work/modules/nspkg"
checkout https://gitly.divio.city/me/stutter.git 29b47cb4b818f95a5308d3c086bd7933b7c176bd "$work/modules/stutter"
checkout https://git.vorelabs.dev/diviocity/vile.git 76646891b77a3d5c6af4a1e42b122cd61dc1654b "$work/modules/vile"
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
