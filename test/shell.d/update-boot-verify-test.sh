#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"
source "$SHELL_TEST_DIR/fixtures/sudo-boundary-test.sh"

# nomarchy update's boot check through the real nomarchy-update-boot, dispatcher
# and platform detector, inside the sudo boundary fixture: every other update
# step is a stub that records itself, and sudo records its arguments. A fake
# boot package's update-verify on disk would record itself and fail if it ran.

copy_boundary_file bin/nomarchy-update
rm "$SUDO_TEST_ROOT/bin/nomarchy-update-boot"
for command in nomarchy-update-boot nomarchy-lifecycle-dispatch nomarchy-hw-platform; do
  ln -sfn "$ROOT/bin/$command" "$SUDO_TEST_ROOT/bin/$command"
done
export NOMARCHY_UPDATE_LOGGED=1

tmp=$boundary_tmp/boot
mkdir -p "$tmp"
fake_platform "$tmp/x86" x86

# A lifecycle root whose update-verify exits with $2.
boot_package() {
  local lifecycle=$1 verify=$2
  rm -rf "$lifecycle"
  mkdir -p "$lifecycle/usr/lib/nomarchy/mac-boot"
  printf '#!/bin/bash\necho update-verify >>%q\necho "the boot files do not match" >&2\nexit %s\n' "$tmp/boot-ran" "$verify" \
    >"$lifecycle/usr/lib/nomarchy/mac-boot/update-verify"
  chmod 755 "$lifecycle"/usr/lib/nomarchy/mac-boot/*
  chmod -R go-w "$lifecycle"
}
boot_package "$tmp/failing" 9

# nomarchy update -y on platform $1 with the boot package in lifecycle root $2.
# The platform's uname goes beside the stubbed steps, first on the PATH.
run_update() {
  local platform=$1 lifecycle=$2
  reset_boundary
  rm -f "$tmp/boot-ran"
  /usr/bin/cp "$tmp/$platform/bin/uname" "$SUDO_TEST_ROOT/bin/uname"
  status=0
  NOMARCHY_LIFECYCLE_ROOT="$lifecycle" \
    "$SUDO_TEST_ROOT/bin/nomarchy-update" -y >"$tmp/out" 2>"$tmp/err" || status=$?
}

reboot_offered() {
  grep -q '^step:nomarchy-update-restart --reboot-only' "$SUDO_TEST_LOG"
}

# The boot check is a no-op, even with a failing boot-package entrypoint on
# disk, and nothing asks for root.
for platform in x86; do
  run_update "$platform" "$tmp/failing"
  (( status == 0 )) || fail "$platform: an update reports success" "status $status: $(cat "$tmp/err")"
  [[ ! -e $tmp/boot-ran ]] || fail "$platform: no boot-package entrypoint runs" "$(cat "$tmp/boot-ran")"
  ! grep -q 'nomarchy-lifecycle-dispatch' "$SUDO_TEST_LOG" || fail "$platform: the boot check asks for no root" "$(cat "$SUDO_TEST_LOG")"
  [[ ! -s $tmp/err ]] || fail "$platform: the boot check prints nothing" "$(cat "$tmp/err")"
  reboot_offered || fail "$platform: the reboot is offered" "$(cat "$SUDO_TEST_LOG")"
done
pass "x86 updates are unchanged: no boot check runs, nothing asks for root and the reboot is offered"

# nomarchy-update-boot takes no operation, so a caller still asking for a
# preflight is a usage error rather than a verification.
status=0
"$SUDO_TEST_ROOT/bin/nomarchy-update-boot" preflight >/dev/null 2>&1 || status=$?
(( status == 2 )) || fail "nomarchy-update-boot refuses an argument" "status $status"
pass "nomarchy-update-boot refuses an argument"
