#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

stub_bin="$test_tmp/bin"
test_home="$test_tmp/home"
launcher_dir="$test_home/Games/battlenet/drive_c/Program Files (x86)/Battle.net"
mkdir -p "$stub_bin" "$launcher_dir"
# An existing launcher avoids the download and partial-prefix prompt.
touch "$launcher_dir/Battle.net Launcher.exe"

cat >"$stub_bin/nomarchy-install-gaming-gpu-lib32" <<'SH'
#!/bin/bash
printf 'drivers\n' >>"$NOMARCHY_TEST_CALLS"
exit "${NOMARCHY_TEST_DRIVER_STATUS:-0}"
SH

cat >"$stub_bin/nomarchy-pkg-add" <<'SH'
#!/bin/bash
printf 'packages %s\n' "$*" >>"$NOMARCHY_TEST_CALLS"
SH

# Never change system files, launch a game, or update the host's desktop cache.
for command in sudo setsid update-desktop-database; do
  printf '#!/bin/bash\nexit 0\n' >"$stub_bin/$command"
done
# Unexpected download or prefix-recovery paths must not reach the host.
for command in curl pkill umu-run; do
  printf '#!/bin/bash\nexit 99\n' >"$stub_bin/$command"
done
chmod +x "$stub_bin"/*

run_installer() {
  local installer="$1" driver_status="$2"

  : >"$test_tmp/calls"
  HOME="$test_home" NOMARCHY_PATH="$ROOT" PATH="$stub_bin:$PATH" \
    NOMARCHY_TEST_CALLS="$test_tmp/calls" NOMARCHY_TEST_DRIVER_STATUS="$driver_status" \
    bash "$ROOT/bin/$installer" >"$test_tmp/output" 2>&1
}

for installer in nomarchy-install-gaming-lutris nomarchy-install-gaming-battlenet; do
  run_installer "$installer" 0 || fail "$installer completes with stubbed dependencies" "$(<"$test_tmp/output")"
  mapfile -t calls <"$test_tmp/calls"
  [[ ${calls[0]:-} == "drivers" && ${calls[1]:-} == "packages "* ]] ||
    fail "$installer installs GPU libraries before umu-launcher dependencies" "$(<"$test_tmp/calls")"
  pass "$installer installs GPU libraries before umu-launcher dependencies"

  if run_installer "$installer" 23; then
    fail "$installer stops when GPU library installation fails"
  else
    status=$?
  fi
  (( status == 23 )) || fail "$installer preserves the GPU library failure status" "$status"
  [[ $(<"$test_tmp/calls") == "drivers" ]] ||
    fail "$installer installs no dependencies after GPU library failure" "$(<"$test_tmp/calls")"
  pass "$installer stops before dependency installation when GPU library installation fails"
done
