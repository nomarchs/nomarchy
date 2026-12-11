#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

detector="$ROOT/bin/nomarchy-hw-platform"
test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

# -p in the shebang is what keeps exported functions and BASH_ENV out, so an
# ordinary Bash launch with a decoy -p argument is refused before it reads anything.
if /usr/bin/bash "$detector" -p >/dev/null 2>"$test_tmp/error"; then
  fail "nomarchy-hw-platform refuses an ordinary Bash launch"
fi
grep -Fq "Refusing an unsafe Bash startup" "$test_tmp/error" || fail "nomarchy-hw-platform explains the refusal" "$(cat "$test_tmp/error")"
pass "the detector refuses an ordinary Bash launch with a decoy -p"

# A caller's environment never changes the answer or runs code in the detector:
# not BASH_ENV, not an exported function, not a PATH of its own.
printf 'echo injected\n' >"$test_tmp/bash_env"
mkdir -p "$test_tmp/bin"
printf '#!/bin/bash\necho injected\n' >"$test_tmp/bin/env"
chmod +x "$test_tmp/bin/env"
echo() { builtin echo injected; }
export -f echo
hostile_env=(BASH_ENV="$test_tmp/bash_env" PATH="$test_tmp/bin:$PATH")

actual=$(env "${hostile_env[@]}" "$detector") || fail "the detector answers"
[[ $actual == "x86" ]] || fail "the detector prints x86 whatever the caller's environment" "actual: $actual"

# Root starts over in an empty environment. Run it as root when the suite is
# root and as namespaced root otherwise.
root_runner=()
if (( EUID != 0 )); then
  root_runner=(unshare --user --map-root-user)
fi
if (( EUID == 0 )) || unshare --user --map-root-user true 2>/dev/null; then
  actual=$(env "${hostile_env[@]}" "${root_runner[@]}" "$detector") || fail "root detects the platform"
  [[ $actual == "x86" ]] || fail "root prints x86 whatever its environment" "actual: $actual"
else
  skip "no unprivileged user namespace; skipping the root probe"
fi
unset -f echo
pass "the detector prints x86 and ignores the caller's environment"
