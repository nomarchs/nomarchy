#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

dispatch="$ROOT/bin/nomarchy-lifecycle-dispatch"

operations=(
  provision-prepare provision-commit provision-verify
  reset-prepare reset-verify reset-commit reset-rollback
  update-verify update-takeover
  luks-slots
  setup-boot setup-system setup-user
  post-install pre-remove
  enable-fingerprint disable-fingerprint
)

# -p in the shebang is what keeps a root caller's exported functions and
# BASH_ENV out, so an ordinary Bash launch with a decoy -p argument is refused
# before it resolves anything.
status=0
output=$(/usr/bin/bash "$dispatch" -p 2>&1) || status=$?
(( status == 126 )) && [[ $output == "Refusing an unsafe Bash startup." ]] ||
  fail "an ordinary Bash launch with a decoy -p is refused" "status $status: $output"
pass "an ordinary Bash launch with a decoy -p is refused"

# x86 registers no platform package: every operation is a no-op and resolves to
# nothing, so each caller keeps its generic path.
for operation in "${operations[@]}"; do
  output=$("$dispatch" "$operation" --flag 2>&1) || fail "$operation is a no-op" "$output"
  [[ -z $output ]] || fail "$operation says nothing" "$output"
  output=$("$dispatch" --resolve "$operation" 2>&1) || fail "$operation resolves" "$output"
  [[ -z $output ]] || fail "$operation resolves to nothing" "$output"
done
pass "every operation is a no-op and resolves to nothing"

for arguments in "" "unknown-operation" "--resolve" "--resolve unknown-operation" "provision-prepare\ provision-commit"; do
  status=0
  eval "set -- $arguments"
  output=$("$dispatch" "$@" 2>&1) || status=$?
  (( status == 2 )) && [[ $output == Usage:* ]] || fail "'$arguments' is a usage error" "status $status: $output"
done
pass "an operation outside the fixed set is a usage error"
