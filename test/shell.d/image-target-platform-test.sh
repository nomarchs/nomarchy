#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

# The image setup reads the platform an image is built for from the manifest
# the builder writes (install/helpers/image-target.sh). Root never reads a
# fixture root, so this runs unprivileged only.
if (( EUID == 0 )); then
  skip "running as root, where image setup ignores fixture roots; skipping the image-target manifest"
  exit 0
fi

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

# $1 name, $2 manifest body. Prints the platform the image setup reads.
read_manifest() {
  local image_root="$test_tmp/images/$1"
  mkdir -p "$image_root/var/lib/nomarchy/image"
  chmod 755 "$image_root/var/lib/nomarchy/image"
  printf '%s' "$2" >"$image_root/var/lib/nomarchy/image/target"
  chmod 644 "$image_root/var/lib/nomarchy/image/target"
  (
    source "$ROOT/install/helpers/image-target.sh"
    NOMARCHY_IMAGE_ROOT=$image_root
    nomarchy_image_init && nomarchy_image_read_manifest && printf '%s\n' "$nomarchy_image_platform"
  )
}

platform=$(read_manifest x86 $'format=1\nplatform=x86\n' 2>"$test_tmp/error") || fail "the image setup reads platform=x86" "$(cat "$test_tmp/error")"
[[ $platform == "x86" ]] || fail "the image setup reads platform=x86" "read: $platform"
# Image builders written before the platform names settled write generic.
platform=$(read_manifest generic $'format=1\nplatform=generic\n' 2>"$test_tmp/error") || fail "the image setup reads platform=generic" "$(cat "$test_tmp/error")"
[[ $platform == "x86" ]] || fail "the image setup reads the old generic name as x86" "read: $platform"
# Comments and keys a later format adds are ignored.
platform=$(read_manifest extra $'# built by a newer builder\nformat=1\nbuilder=next\nplatform=x86\n' 2>"$test_tmp/error") ||
  fail "the image setup ignores comments and unknown keys" "$(cat "$test_tmp/error")"
[[ $platform == "x86" ]] || fail "the image setup ignores comments and unknown keys" "read: $platform"
pass "the image setup reads x86 and the old generic name"

# $1 name, $2 manifest body, $3 the refusal, $4 description.
refused() {
  if read_manifest "$1" "$2" >/dev/null 2>"$test_tmp/error"; then
    fail "$4"
  fi
  grep -Fq -- "$3" "$test_tmp/error" || fail "$4" "$(cat "$test_tmp/error")"
}

refused no-format $'platform=x86\n' "is not format=1" "a manifest without a format is refused"
refused format-2 $'format=2\nplatform=x86\n' "is not format=1" "a manifest of another format is refused"
refused empty "" "is not format=1" "an empty manifest is refused"
refused no-platform $'format=1\n' "names no known platform: none" "a manifest naming no platform is refused"
refused bare-line $'format=1\nx86\n' "is malformed: x86" "a manifest line without a key is refused"
for platform in aarch64 aarch64-apple apple-silicon; do
  refused "arm-$platform" "format=1"$'\n'"platform=$platform"$'\n' "names no known platform: $platform" "a manifest naming $platform is refused"
done
pass "a manifest that names no x86 image is refused"
