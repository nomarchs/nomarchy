#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/base-test.sh"

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

home="$tmpdir/home"
nomarchy_path="$tmpdir/nomarchy"

mkdir -p "$home/.config/hypr" "$nomarchy_path/config/hypr"

cat >"$nomarchy_path/config/hypr/bindings.lua" <<'EOF'
-- refreshed from NOMARCHY_PATH
EOF

cat >"$home/.config/hypr/bindings.lua" <<'EOF'
-- existing user config
EOF

HOME="$home" NOMARCHY_PATH="$nomarchy_path" "$ROOT/bin/nomarchy-refresh-config" hypr/bindings.lua >/dev/null

cmp -s "$nomarchy_path/config/hypr/bindings.lua" "$home/.config/hypr/bindings.lua" ||
  fail "refresh-config copies from NOMARCHY_PATH/config"

backup=$(find "$home/.config/hypr" -name 'bindings.lua.bak.*' -print -quit)
[[ -n $backup ]] || fail "refresh-config backs up replaced user config"
grep -Fq -- '-- existing user config' "$backup" ||
  fail "refresh-config backup contains previous user config"

pass "refresh-config copies from NOMARCHY_PATH/config and backs up existing files"

if HOME="$home" NOMARCHY_PATH="$nomarchy_path" "$ROOT/bin/nomarchy-refresh-config" hypr/missing.lua >"$tmpdir/out" 2>"$tmpdir/err"; then
  fail "refresh-config rejects configs missing from NOMARCHY_PATH/config"
fi

grep -Fq 'Not a shipped user config: hypr/missing.lua' "$tmpdir/err" ||
  fail "refresh-config reports missing shipped config"

pass "refresh-config validates against NOMARCHY_PATH/config"
