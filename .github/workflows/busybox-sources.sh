#!/usr/bin/env bash
set -euo pipefail

work="$(mktemp -d "$RUNNER_TEMP/busybox-sources.XXXXXX")"
mkdir "$work/modules"

github_source() {
  local repo="$1" revision="$2" destination="$3"
  printf 'Fetching %s at %s\n' "$repo" "$revision"
  git init --quiet "$destination"
  timeout --kill-after=5s 120s git -C "$destination" fetch --quiet --no-tags --depth=1 \
    "https://github.com/$repo.git" "$revision"
  git -C "$destination" checkout --quiet --detach FETCH_HEAD
}

port_source() {
  local url="$1" revision="$2" destination="$3" attempt checkout
  printf 'Fetching %s at %s\n' "$url" "$revision"
  for attempt in 1 2 3; do
    checkout="$(mktemp -d "$work/fetch.XXXXXX")"
    if timeout --kill-after=5s 90s git \
      -c http.version=HTTP/1.1 -c http.lowSpeedLimit=1 -c http.lowSpeedTime=30 \
      clone --quiet --no-checkout "$url" "$checkout"; then
      git -C "$checkout" checkout --quiet --detach "$revision"
      mv "$checkout" "$destination"
      return
    fi
    if [[ "$attempt" != 3 ]]; then
      sleep "$((attempt * 5))"
    fi
  done
  printf 'Failed to fetch %s after three attempts\n' "$url" >&2
  return 1
}

stutter_source() {
  local destination="$1" file
  local revision=29b47cb4b818f95a5308d3c086bd7933b7c176bd
  printf 'Fetching the stutter module at %s\n' "$revision"
  mkdir "$destination"
  # Gitly's git-upload-pack endpoint can stall for stutter. Fetch the
  # build inputs by immutable revision and verify each against that commit.
  for file in config.v main.v values.v v.mod; do
    curl --http1.1 --fail --silent --show-error --max-time 12 --retry 4 \
      --output "$destination/$file" "https://gitly.divio.city/me/stutter/raw/$revision/$file"
  done
  (
    cd "$destination"
    sha256sum --strict --check <<'SUMS'
36531577a645b2965dc92671cf28877e2cdf75d7205a90b28885791b01fbb0d5  config.v
3926953fed19e4c6d35f0b49663ac9cb0864011e4a266cbe09abbe10f2dc3886  main.v
ef1a2d549ee046cf8f3c3e9591c894a00b74e56a62d0a0489c6f3891edc504aa  values.v
4f4f35118140a0ebedbdc6cbe5166d5d7ba3eb06db88b87676fa8adf9356d2ca  v.mod
SUMS
  )
}

# Use the host compiler and the same vpac dependency revisions as the port.
github_source vlang/v 98b382c5d2a1ed264d67a7d9da21c6db55a76c7e "$work/v"
github_source vlang/vc 78ffb54ae0a6b3062ae3d7f90c793d6073e17e41 "$work/v/vc"
port_source https://git.vorelabs.dev/diviocity/vpac.git e7147c7fac0dc130fe03c7accf07c75a88188d3d "$work/vpac"
port_source https://gitly.divio.city/me/nspkg.git c01b0795d1db56c7bce2539b2c46b110637fdc1a "$work/modules/nspkg"
stutter_source "$work/modules/stutter"
port_source https://git.vorelabs.dev/diviocity/vile.git 76646891b77a3d5c6af4a1e42b122cd61dc1654b "$work/modules/vile"
tar -C "$work" --exclude='vpac/.git' --exclude='modules/*/.git' \
  --zstd -cf "$RUNNER_TEMP/busybox-host-sources.tar.zst" v vpac modules
