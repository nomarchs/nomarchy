#!/bin/bash

set -euo pipefail

# Programs written for Omarchy still call these seven commands. Each is a
# one-line wrapper in bin/ that execs its nomarchy counterpart; no other
# omarchy-* command is shipped.

source "$(dirname "$0")/base-test.sh"

expected=(
  omarchy-hook
  omarchy-i18n
  omarchy-notification-send
  omarchy-shell
  omarchy-theme-bg-next
  omarchy-theme-set
  omarchy-version
)

mapfile -t actual < <(cd "$ROOT/bin" && find . -maxdepth 1 -name 'omarchy*' -printf '%f\n' | sort)
[[ ${actual[*]} == "${expected[*]}" ]] || fail "bin/ holds exactly the seven omarchy-* bridges" "actual: ${actual[*]}"
pass "bin/ holds exactly the seven omarchy-* bridges"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT
stubs="$test_tmp/stubs"
mkdir -p "$stubs"

for name in "${expected[@]}"; do
  target=nomarchy-${name#omarchy-}
  bridge="$ROOT/bin/$name"

  [[ -f $bridge && ! -L $bridge && -x $bridge ]] || fail "$name is a plain executable file, not a symlink"
  [[ $(sed -n 1p "$bridge") == '#!/bin/bash' ]] || fail "$name starts with a bash shebang"
  if [[ $name == omarchy-shell ]]; then
    # Also maps the old IPC timeout variable; checked below.
    [[ $(grep -Evc '^[[:space:]]*(#|$)' "$bridge") == 4 ]] || fail "$name is the exec plus the timeout mapping"
  else
    [[ $(grep -Evc '^[[:space:]]*(#|$)' "$bridge") == 1 ]] || fail "$name has a single command line"
  fi
  grep -Fxq "exec $target \"\$@\"" "$bridge" || fail "$name execs $target with its arguments"
  grep -q '^# .*needed by' "$bridge" || fail "$name says which foreign program needs it"

  printf '#!/bin/bash\nprintf "%%s|%%s\\n" "${0##*/}" "$*"\n' >"$stubs/$target"
  chmod +x "$stubs/$target"
  # The bridge is run by path, so a host-installed /usr/bin/omarchy-* cannot
  # stand in for it; the stub in front of PATH proves where it hands over.
  out=$(PATH="$stubs:$ROOT/bin:$PATH" "$bridge" one "two words")
  [[ $out == "$target|one two words" ]] || fail "$name runs $target with its arguments" "got: $out"
done
pass "each bridge execs its nomarchy counterpart with the arguments it got"

printf '#!/bin/bash\nprintf "[%%s]\\n" "${NOMARCHY_SHELL_IPC_TIMEOUT-unset}"\n' >"$stubs/nomarchy-shell"
shell_timeout() { env -u NOMARCHY_SHELL_IPC_TIMEOUT -u OMARCHY_SHELL_IPC_TIMEOUT "$@" PATH="$stubs:$ROOT/bin:$PATH" "$ROOT/bin/omarchy-shell"; }
[[ $(shell_timeout OMARCHY_SHELL_IPC_TIMEOUT=7s) == "[7s]" ]] || fail "omarchy-shell passes the old timeout variable on as the new one"
[[ $(shell_timeout NOMARCHY_SHELL_IPC_TIMEOUT=3s OMARCHY_SHELL_IPC_TIMEOUT=7s) == "[3s]" ]] || fail "the new timeout variable wins over the old one"
[[ $(shell_timeout) == "[unset]" ]] || fail "omarchy-shell leaves the timeout unset when neither variable is set"
pass "omarchy-shell maps OMARCHY_SHELL_IPC_TIMEOUT to NOMARCHY_SHELL_IPC_TIMEOUT"

via_bridge=$(PATH="$ROOT/bin:$PATH" NOMARCHY_PATH="$ROOT" "$ROOT/bin/omarchy-version")
direct=$(PATH="$ROOT/bin:$PATH" NOMARCHY_PATH="$ROOT" "$ROOT/bin/nomarchy-version")
[[ -n $direct && $via_bridge == "$direct" ]] || fail "omarchy-version prints what nomarchy-version prints" "bridge: $via_bridge direct: $direct"
pass "omarchy-version matches nomarchy-version"
