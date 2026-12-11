#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"
require_command python3
require_command pacman-conf

# The repositories are a pacman.conf and mirrorlist, copied into place whole
# on a refresh, a channel change and at install finalization.

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

templates=$ROOT/default/pacman

# ── the templates ────────────────────────────────────────────────────────────

# pacman reads the repository list from the template, with its mirrorlist
# standing in for /etc/pacman.d/mirrorlist.
sed "s|/etc/pacman.d/mirrorlist|$templates/mirrorlist|" "$templates/pacman.conf" >"$work/pacman.conf"
list=$(pacman-conf --config "$work/pacman.conf" --repo-list | tr '\n' ' ') || fail "pacman reads the template"
[[ $list == "core extra multilib nomarchy " ]] || fail "repositories in order" "$list"
# $arch and $repo stay literal: pacman fills them in on the machine.
servers=$(sed -n '/^\[nomarchy\]/,/^\[/s/^Server = //p' "$templates/pacman.conf" | tr '\n' ' ')
[[ $servers == 'https://pkgs1.nomarchy.dev/$repo/$arch https://pkgs2.nomarchy.dev/$repo/$arch ' ]] ||
  fail "Nomarchy's repository on both mirrors" "$servers"
mirror=$(sed -n 's/^Server = //p' "$templates/mirrorlist" | head -1)
[[ $mirror == 'https://geo.mirror.pkgbuild.com/$repo/os/$arch' ]] || fail "Arch's own mirrors" "$mirror"
! grep -q 'nomarchy\.org' "$templates/pacman.conf" "$templates/mirrorlist" ||
  fail "nothing comes from Nomarchy's servers"
pass "the templates put Nomarchy's repository after Arch's, on Arch's own mirrors"

# ── install finalization ─────────────────────────────────────────────────────

# Finalization restores the templates through nomarchy-apply-pacman, whose copy
# here writes into the test's etc rather than the host's.
finalize_root=$work/finalize-root
mkdir -p "$finalize_root/bin" "$finalize_root/default"
cp -r "$ROOT/default/pacman" "$ROOT/default/regions" "$finalize_root/default/"
target_root='target="${1:-/}"'
grep -Fqx "  $target_root" "$ROOT/bin/nomarchy-apply-pacman" || fail "nomarchy-apply-pacman still names its target root"
sed "s|^  $target_root\$|  target=\"\${1:-$work}\"|" "$ROOT/bin/nomarchy-apply-pacman" >"$finalize_root/bin/nomarchy-apply-pacman"
chmod +x "$finalize_root/bin/nomarchy-apply-pacman"
mkdir -p "$work/etc/pacman.d"
printf 'offline\n' | tee "$work/etc/pacman.conf" >"$work/etc/pacman.d/mirrorlist"
NOMARCHY_PATH=$finalize_root bash -e -c 'source "$1"' bash "$ROOT/install/post-install/pacman.sh" >/dev/null || fail "finalization"
cmp -s "$work/etc/pacman.conf" "$templates/pacman.conf" || fail "finalization copies the template"
cmp -s "$work/etc/pacman.d/mirrorlist" "$templates/mirrorlist" || fail "finalization copies the mirrorlist"
pass "install finalization replaces the offline config with the template and mirrorlist"

# ── refresh through the command, with every privileged step a stand-in ───────

rm -rf "$work"
source "$SHELL_TEST_DIR/fixtures/sudo-boundary-test.sh"
copy_boundary_file bin/nomarchy-refresh-pacman
copy_boundary_file bin/nomarchy-apply-pacman

refresh() {
  "$SUDO_TEST_ROOT/bin/nomarchy-refresh-pacman" "$@" >"$boundary_tmp/output" 2>&1
}
events() {
  grep -vE '^sudo (-h|-k)$' "$SUDO_TEST_LOG" || true
}

templates=$SUDO_TEST_ROOT/default/pacman
# "stable" is what older callers still pass; it changes nothing about the run.
for args in "" stable; do
  reset_boundary
  refresh $args || fail "refresh '$args'" "$(cat "$boundary_tmp/output")"
  python3 - "$SUDO_TEST_LOG" "$templates" <<'PY2'
import sys
events = open(sys.argv[1]).read().splitlines()
templates = sys.argv[2]
# The caller renders from the templates; root backs up and copies the result.
copies = [e for e in events if e.startswith('step:cp ')]
assert len(copies) == 6, events
rendered = copies[0].split()[-1].rsplit('/', 1)[0]
expected = [
  f'step:cp {templates}/pacman.conf {rendered}/pacman.conf',
  f'step:cp {templates}/mirrorlist {rendered}/mirrorlist',
  'step:cp -f /etc/pacman.conf /etc/pacman.conf.bak',
  'step:cp -f /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.bak',
  f'step:cp -f {rendered}/pacman.conf /etc/pacman.conf',
  f'step:cp -f {rendered}/mirrorlist /etc/pacman.d/mirrorlist',
]
assert copies == expected, events
hook = events.index('step:nomarchy-hook pre-refresh-pacman')
transaction = events.index('step:pacman -Syyuu --noconfirm')
assert events.index(expected[-1]) < hook < transaction, events
PY2
done
pass "a refresh renders and copies the templates, then runs the hook and the upgrade, with or without a leftover stable argument"

for args in invalid rc edge dev "stable extra"; do
  reset_boundary
  if refresh $args; then fail "refresh accepts '$args'"; fi
  [[ -z $(events) ]] || fail "refresh '$args' changes nothing" "$(events)"
done
pass "any argument but a leftover stable is refused before anything changes"
