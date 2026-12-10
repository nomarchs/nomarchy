#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

# The two setup leaves and first run call the platform's own setup through the
# real dispatcher, a no-op on x86 even with platform entrypoints on disk.

hardware_leaf="$ROOT/install/hardware/platform-setup.sh"
user_leaf="$ROOT/install/user/platform-setup.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fake_platform "$tmp/x86" x86

lifecycle=$tmp/lifecycle
mkdir -p "$lifecycle/usr/lib/nomarchy/mac" "$lifecycle/usr/lib/nomarchy/mac-boot"
for entry in mac/setup-system mac/setup-user mac-boot/setup-boot; do
  operation=${entry#*/}
  cat >"$lifecycle/usr/lib/nomarchy/$entry" <<SH
#!/bin/bash
{ printf '%s' "$operation"; (( \$# == 0 )) || printf ' %s' "\$@"; echo; } >>"$tmp/ran"
[[ ! -e $tmp/fail && ! -e $tmp/fail-$operation ]]
SH
  chmod 755 "$lifecycle/usr/lib/nomarchy/$entry"
done
chmod -R go-w "$lifecycle"

# Sources a leaf as run_logged does, on a platform fixture.
leaf() {
  local platform=$1 script=$2
  shift 2
  rm -f "$tmp/ran"
  env "$@" NOMARCHY_LIFECYCLE_ROOT="$lifecycle" \
    PATH="$tmp/$platform/bin:$ROOT/bin:$PATH" bash -eE -c 'source "$1"' bash "$script" >"$tmp/output" 2>&1
}

# ── system setup ─────────────────────────────────────────────────────────────

touch "$tmp/fail"
leaf x86 "$hardware_leaf" NOMARCHY_IMAGE_DEFERRED_HARDWARE=1 || fail "x86: the system setup leaf is a no-op" "$(cat "$tmp/output")"
[[ ! -e $tmp/ran && ! -s $tmp/output ]] || fail "x86: the system setup leaf runs nothing and says nothing" "$(cat "$tmp/output")"
rm -f "$tmp/fail"
pass "x86: the system setup leaf is a no-op, even with platform entrypoints on disk"

# ── user setup ───────────────────────────────────────────────────────────────

touch "$tmp/fail"
leaf x86 "$user_leaf" NOMARCHY_IMAGE_ROOT="$tmp/booted" || fail "x86: the user setup leaf is a no-op" "$(cat "$tmp/output")"
[[ ! -e $tmp/ran && ! -s $tmp/output ]] || fail "x86: the user setup leaf runs nothing and says nothing" "$(cat "$tmp/output")"
rm -f "$tmp/fail"
mkdir -p "$tmp/image/var/lib/nomarchy/image"
: >"$tmp/image/var/lib/nomarchy/image/target"
leaf x86 "$user_leaf" NOMARCHY_IMAGE_ROOT="$tmp/image" || fail "x86: the user setup leaf succeeds in an image build"
[[ ! -e $tmp/ran && $(cat "$tmp/output") == *"waits for first run on the machine"* ]] ||
  fail "x86: an image build leaves the platform's user setup to first run" "$(cat "$tmp/output")"
pass "x86: the user setup leaf is a no-op, even with platform entrypoints on disk, and waits for the machine in an image build"

# ── first run ────────────────────────────────────────────────────────────────

# First run on the machine asks for setup-user once the session is up; x86
# registers none, so first run completes.
first_bin=$tmp/first-bin
first_root=$tmp/nomarchy
mkdir -p "$first_bin" "$first_root/install/user/first-run" "$tmp/home"
cat >"$first_bin/nomarchy-done" <<'SH'
#!/bin/bash
case "$1:$2" in
  check:first-run-user) exit 1 ;;
  mark:first-run-user) touch "$FIRST_RUN_MARKER" ;;
esac
SH
for helper in nomarchy-provision-user nomarchy-hook-install nomarchy-notification-wait; do
  printf '#!/bin/bash\nexit 0\n' >"$first_bin/$helper"
done
chmod +x "$first_bin"/*
for script in "$ROOT"/install/user/first-run/*.sh; do
  printf 'exit 0\n' >"$first_root/install/user/first-run/${script##*/}"
done

first_run() {
  local platform=$1
  rm -f "$tmp/ran" "$tmp/first-run-marker" "$tmp/home/.local/state/nomarchy/first-run.log"
  HOME="$tmp/home" NOMARCHY_PATH="$first_root" FIRST_RUN_MARKER="$tmp/first-run-marker" \
    NOMARCHY_LIFECYCLE_ROOT="$lifecycle" \
    PATH="$first_bin:$tmp/$platform/bin:$ROOT/bin:$PATH" bash "$ROOT/bin/nomarchy-provision-first-run" >"$tmp/output" 2>&1
}

touch "$tmp/fail"
first_run x86 || fail "x86: first run finishes"
[[ ! -e $tmp/ran && -e $tmp/first-run-marker ]] || fail "x86: first run runs no platform setup and completes"
rm -f "$tmp/fail"
pass "x86: first run runs no platform setup and completes"
