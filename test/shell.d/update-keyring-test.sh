#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

stub_bin="$test_tmp/bin"
log_file="$test_tmp/keyring.log"
mkdir -p "$stub_bin"

# Behavior is driven by env vars so each case can pick its failure point:
# KEYRING_TEST_PKG_MISSING     exit status of nomarchy-pkg-missing (default 1: installed)
# KEYRING_TEST_LIST_FAIL_ON    which --list-keys call fails, counted per run (default: none)
# KEYRING_TEST_CURL_FAIL       mirrors whose key download fails: pkgs1, pkgs2 or both
# KEYRING_TEST_REINSTALL_STATUS exit status of the archlinux-keyring refresh (default 0)
# KEYRING_TEST_WARN=1          pacman prints --needed's notice and another warning

cat >"$stub_bin/sudo" <<'SH'
#!/bin/bash

printf 'sudo' >>"$KEYRING_TEST_LOG"
for arg in "$@"; do
  printf '\t%s' "$arg" >>"$KEYRING_TEST_LOG"
done
printf '\n' >>"$KEYRING_TEST_LOG"

if [[ $1 == "pacman-key" && $2 == "--list-keys" ]]; then
  calls_file="$KEYRING_TEST_DIR/list-calls"
  calls=$(( $(cat "$calls_file" 2>/dev/null || echo 0) + 1 ))
  echo "$calls" >"$calls_file"
  if [[ ${KEYRING_TEST_LIST_FAIL_ON:-} == "$calls" ]]; then
    exit 1
  fi
  exit 0
fi

if [[ $1 == "pacman-key" && $2 == "--lsign-key" ]]; then
  exit 0
fi

if [[ $1 == "pacman" && $* == *archlinux-keyring* ]]; then
  # What --needed prints for a keyring that is already current, plus a
  # warning that must still reach the person running the update.
  if [[ ${KEYRING_TEST_WARN:-0} == 1 ]]; then
    echo "warning: archlinux-keyring-20260909-1 is up to date -- skipping" >&2
    echo "warning: nomarchy-keyring-20251027-1 is up to date -- skipping" >&2
    echo "warning: some other warning" >&2
    echo " there is nothing to do"
  fi
  exit "${KEYRING_TEST_REINSTALL_STATUS:-0}"
fi

exit 0
SH
chmod +x "$stub_bin/sudo"

cat >"$stub_bin/curl" <<'SH'
#!/bin/bash

url=${!#}
printf 'curl\t%s\n' "$url" >>"$KEYRING_TEST_LOG"
for host in ${KEYRING_TEST_CURL_FAIL:-}; do
  [[ $url != "https://$host.nomarchy.dev/"* ]] || exit 22
done
while (( $# )); do
  [[ $1 == "-o" ]] && printf 'key\n' >"$2"
  shift
done
exit 0
SH
chmod +x "$stub_bin/curl"

cat >"$stub_bin/nomarchy-pkg-missing" <<'SH'
#!/bin/bash

exit "${KEYRING_TEST_PKG_MISSING:-1}"
SH
chmod +x "$stub_bin/nomarchy-pkg-missing"

cat >"$stub_bin/nomarchy-pkg-add" <<'SH'
#!/bin/bash

printf 'pkg-add\t%s\n' "$1" >>"$KEYRING_TEST_LOG"
exit 0
SH
chmod +x "$stub_bin/nomarchy-pkg-add"

run_keyring() {
  KEYRING_TEST_LOG="$log_file" \
    KEYRING_TEST_DIR="$test_tmp" \
    PATH="$stub_bin:$PATH" \
    "$ROOT/bin/nomarchy-update-keyring" "$@"
}

# Everything healthy: the key and package are present, the reinstall works.
: >"$log_file"
rm -f "$test_tmp/list-calls"
# stderr goes through a pipe read to EOF: the script's filtering grep runs in a
# process substitution, which can still be writing after the script exits.
KEYRING_TEST_WARN=1 run_keyring 2>&1 >"$test_tmp/ok.out" | cat >"$test_tmp/ok.err"

grep -F "Keys are correct" "$test_tmp/ok.out" >/dev/null ||
  fail "update-keyring reports success when the keyring is healthy" "$(cat "$test_tmp/ok.out")"
pass "update-keyring reports success when the keyring is healthy"

grep -Eq $'^sudo\tpacman\t-Sy\t--needed\t--noconfirm\tarchlinux-keyring\tnomarchy-keyring$' "$log_file" ||
  fail "update-keyring refreshes the Arch and Nomarchy keyrings, installing only newer ones" "$(cat "$log_file")"
pass "update-keyring refreshes the Arch and Nomarchy keyrings, installing only newer ones"

if grep -F "is up to date" "$test_tmp/ok.err" >/dev/null || ! grep -Fx "warning: some other warning" "$test_tmp/ok.err" >/dev/null; then
  fail "update-keyring hides only the up-to-date notice of a current keyring" "$(cat "$test_tmp/ok.err")"
fi
pass "update-keyring hides only the up-to-date notice of a current keyring"

# Key and package missing# Key and package missing: the key comes from Nomarchy's mirror, only
# its fingerprint is signed, and the keyring package follows.
nomarchy_key=218E346DFA0ADB9433EC3792610DD9DAF90DFD89
: >"$log_file"
rm -f "$test_tmp/list-calls"
KEYRING_TEST_PKG_MISSING=0 run_keyring >"$test_tmp/populate.out"
grep -F "Keys are correct" "$test_tmp/populate.out" >/dev/null ||
  fail "update-keyring populates a missing Nomarchy keyring and reports success" "$(cat "$test_tmp/populate.out")"
for expected in $'^curl\thttps://pkgs1.nomarchy.dev/nomarchy.gpg$' $'^sudo\tpacman-key\t--add\t' \
  $'^sudo\tpacman-key\t--lsign-key\t'"$nomarchy_key"'$' $'^pkg-add\tnomarchy-keyring$'; do
  grep -Eq "$expected" "$log_file" ||
    fail "update-keyring populates a missing Nomarchy keyring and reports success" "$(cat "$log_file")"
done
if grep -q 'recv-keys' "$log_file"; then
  fail "the key comes from Nomarchy's mirror, not a keyserver" "$(cat "$log_file")"
fi
add_line=$(grep -nE $'^sudo\tpacman-key\t--add\t' "$log_file" | cut -d: -f1 || true)
sync_line=$(grep -nxE $'sudo\tpacman\t-Sy' "$log_file" | cut -d: -f1 || true)
pkg_line=$(grep -nE $'^pkg-add\tnomarchy-keyring$' "$log_file" | cut -d: -f1 || true)
[[ -n $add_line && -n $sync_line && -n $pkg_line ]] && (( add_line < sync_line && sync_line < pkg_line )) ||
  fail "the key is added before the sync, and the sync before the keyring package" "$(cat "$log_file")"
pass "update-keyring populates a missing Nomarchy keyring from the mirror and reports success"

: >"$log_file"
rm -f "$test_tmp/list-calls"
KEYRING_TEST_PKG_MISSING=0 KEYRING_TEST_CURL_FAIL=pkgs1 run_keyring >"$test_tmp/fallback.out" 2>&1 ||
  fail "update-keyring falls back to the second mirror" "$(cat "$test_tmp/fallback.out")"
grep -Eq $'^curl\thttps://pkgs2.nomarchy.dev/nomarchy.gpg$' "$log_file" ||
  fail "update-keyring falls back to the second mirror" "$(cat "$log_file")"
pass "update-keyring falls back to the second mirror for the key"

# Neither mirror answering must stop the script before anything is trusted.
: >"$log_file"
rm -f "$test_tmp/list-calls"
if KEYRING_TEST_PKG_MISSING=0 KEYRING_TEST_CURL_FAIL="pkgs1 pkgs2" run_keyring >"$test_tmp/curl.out" 2>&1; then
  fail "update-keyring fails when no mirror serves the key"
fi
if grep -Eq 'Keys are correct' "$test_tmp/curl.out" || grep -Eq 'pacman-key\t--(add|lsign-key)' "$log_file"; then
  fail "update-keyring stops at the failed download instead of signing anyway" "$(cat "$log_file")"
fi
pass "update-keyring fails when no mirror serves the key"

# A failed archlinux-keyring reinstall must not end in success either.
: >"$log_file"
rm -f "$test_tmp/list-calls"
if KEYRING_TEST_REINSTALL_STATUS=1 run_keyring >"$test_tmp/reinstall.out" 2>&1; then
  fail "update-keyring fails when the archlinux-keyring reinstall fails"
fi
if grep -F "Keys are correct" "$test_tmp/reinstall.out" >/dev/null; then
  fail "update-keyring fails when the archlinux-keyring reinstall fails" "$(cat "$test_tmp/reinstall.out")"
fi
pass "update-keyring fails when the archlinux-keyring reinstall fails"

# The closing check is what backs the success line: the first --list-keys
# passes (key present, populate skipped), the verifying one fails.
: >"$log_file"
rm -f "$test_tmp/list-calls"
if KEYRING_TEST_LIST_FAIL_ON=2 run_keyring >"$test_tmp/verify.out" 2>&1; then
  fail "update-keyring fails when the final key check fails"
fi
if grep -F "Keys are correct" "$test_tmp/verify.out" >/dev/null; then
  fail "update-keyring fails when the final key check fails" "$(cat "$test_tmp/verify.out")"
fi
pass "update-keyring fails when the final key check fails"
