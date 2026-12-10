#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"
require_command python3
require_command pacman-conf

# The repositories are a pacman.conf and mirrorlist per channel, copied into
# place whole on a channel change and at install finalization.

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export OMARCHY_PATH="$ROOT"
source "$ROOT/install/helpers/pacman.sh"

templates=$ROOT/default/pacman

# ── the templates ────────────────────────────────────────────────────────────

[[ $(omarchy_pacman_templates x86) == "$ROOT/default/pacman" ]] || fail "x86 keeps its templates in default/pacman"
[[ $(omarchy_pacman_default_channel x86) == stable ]] || fail "x86 defaults to stable"
[[ $(omarchy_pacman_dev_channel x86) == stable ]] || fail "a dev checkout on x86 uses stable"
for platform in aarch64 riscv; do
  ! omarchy_pacman_templates "$platform" 2>/dev/null || fail "$platform has no templates"
  ! omarchy_pacman_default_channel "$platform" 2>/dev/null || fail "$platform has no default channel"
done
pass "x86's templates sit in default/pacman, its only channel is stable, and no other platform has any"

# pacman reads each repository list from the template, with its mirrorlist
# standing in for /etc/pacman.d/mirrorlist.
repos() {
  local templates=$1 channel=$2
  sed "s|/etc/pacman.d/mirrorlist|$templates/mirrorlist-$channel|" "$templates/pacman-$channel.conf" >"$work/pacman.conf"
  pacman-conf --config "$work/pacman.conf" --repo-list | tr '\n' ' '
}
[[ -f $templates/pacman-stable.conf && -f $templates/mirrorlist-stable ]] || fail "x86 has a stable template and mirrorlist"
for channel in rc edge; do
  [[ ! -e $templates/pacman-$channel.conf && ! -e $templates/mirrorlist-$channel ]] || fail "x86 has no $channel template"
done
list=$(repos "$templates" stable) || fail "pacman reads the template"
[[ $list == "core extra multilib nomarchy " ]] || fail "repositories in order" "$list"
# $arch and $repo stay literal: pacman fills them in on the machine.
servers=$(sed -n '/^\[nomarchy\]/,/^\[/s/^Server = //p' "$templates/pacman-stable.conf" | tr '\n' ' ')
[[ $servers == 'https://pkgs1.nomarchy.dev/$repo/$arch https://pkgs2.nomarchy.dev/$repo/$arch ' ]] ||
  fail "Nomarchy's repository on both mirrors" "$servers"
# Arch's own mirrors, which name no channel.
mirror=$(sed -n 's/^Server = //p' "$templates/mirrorlist-stable" | head -1)
[[ $mirror == 'https://geo.mirror.pkgbuild.com/$repo/os/$arch' ]] || fail "Arch's own mirrors" "$mirror"
! grep -q 'omarchy\.org' "$templates/pacman-stable.conf" "$templates/mirrorlist-stable" ||
  fail "nothing comes from Omarchy's servers"
pass "x86 has its single channel on Nomarchy's repository and Arch's mirrors"

# omarchy-version-channel names each template pair's channel: the menu's
# checkmarks and a refresh with no channel go by it.
sed -e "s|/etc/pacman.d/mirrorlist|$work/mirrorlist|g" -e "s|/etc/pacman.conf|$work/pacman.conf|g" \
  "$ROOT/bin/omarchy-version-channel" >"$work/version-channel"
cp "$templates/pacman-stable.conf" "$work/pacman.conf"
cp "$templates/mirrorlist-stable" "$work/mirrorlist"
said=$(bash "$work/version-channel")
[[ $said == "stable" ]] || fail "omarchy-version-channel names the stable templates" "$said"
pass "omarchy-version-channel names the channel of the templates"

# ── install finalization ─────────────────────────────────────────────────────

finalize_bin=$work/finalize-bin
mkdir -p "$finalize_bin"
printf '#!/bin/bash\necho "$PLATFORM"\n' >"$finalize_bin/omarchy-hw-platform"
chmod +x "$finalize_bin"/*
# Finalization restores the templates through omarchy-apply-pacman, whose copy
# here writes into the test's etc rather than the host's.
finalize_root=$work/finalize-root
mkdir -p "$finalize_root/bin" "$finalize_root/install/post-install" "$finalize_root/default"
cp -r "$ROOT/install/helpers" "$finalize_root/install/"
cp -r "$ROOT/default/pacman" "$ROOT/default/regions" "$finalize_root/default/"
cp "$ROOT/install/post-install/pacman.sh" "$work/finalize.sh"
target_etc='etc="${2:-/}/etc"'
grep -Fqx "  $target_etc" "$ROOT/bin/omarchy-apply-pacman" || fail "omarchy-apply-pacman still names its target etc"
sed "s|^  $target_etc\$|  etc=\"\${2:-$work}/etc\"|" "$ROOT/bin/omarchy-apply-pacman" >"$finalize_root/bin/omarchy-apply-pacman"
chmod +x "$finalize_root/bin/omarchy-apply-pacman"
mkdir -p "$work/install/hardware"
: >"$work/install/hardware/pacman.sh"

# An install built for a channel x86 has no templates for, or for none, gets
# stable.
for channel in stable rc edge ""; do
  rm -rf "$work/etc"
  mkdir -p "$work/etc/pacman.d"
  printf 'offline\n' | tee "$work/etc/pacman.conf" >"$work/etc/pacman.d/mirrorlist"
  OMARCHY_PATH=$finalize_root OMARCHY_MIRROR=$channel PLATFORM=x86 OMARCHY_INSTALL="$work/install" PATH="$finalize_bin:$PATH" \
    bash -e -c 'source "$1"' bash "$work/finalize.sh" >/dev/null || fail "finalization on '$channel'"
  cmp -s "$work/etc/pacman.conf" "$templates/pacman-stable.conf" || fail "'$channel': finalization copies the stable template"
  cmp -s "$work/etc/pacman.d/mirrorlist" "$templates/mirrorlist-stable" || fail "'$channel': finalization copies the stable mirrorlist"
done
pass "install finalization copies the stable template and mirrorlist, whatever channel the install was built for"

# ── refresh through the command, with every privileged step a stand-in ───────

rm -rf "$work"
source "$SHELL_TEST_DIR/fixtures/sudo-boundary-test.sh"
copy_boundary_file bin/omarchy-refresh-pacman
copy_boundary_file bin/omarchy-apply-pacman
cat >"$SUDO_TEST_ROOT/bin/omarchy-channel-current" <<'STUB'
#!/bin/bash
[[ ${SUDO_TEST_CHANNEL_FAIL:-0} != "1" ]] || exit 1
echo "${SUDO_TEST_CHANNEL:-unknown}"
STUB
chmod +x "$SUDO_TEST_ROOT/bin/omarchy-channel-current"

refresh() {
  "$SUDO_TEST_ROOT/bin/omarchy-refresh-pacman" "$@" >"$boundary_tmp/output" 2>&1
}
events() {
  grep -vE '^sudo (-h|-k)$' "$SUDO_TEST_LOG" || true
}

templates=$SUDO_TEST_ROOT/default/pacman
# No channel named refreshes to the platform's default one.
for channel in stable ""; do
  reset_boundary
  SUDO_TEST_PLATFORM=x86 refresh $channel || fail "x86 refreshes to '$channel'" "$(cat "$boundary_tmp/output")"
  [[ -n $channel ]] || channel=$(omarchy_pacman_default_channel x86)
  python3 - "$SUDO_TEST_LOG" "$templates" "$channel" <<'PY'
import sys
events = open(sys.argv[1]).read().splitlines()
templates, channel = sys.argv[2:]
# The caller renders from the platform's templates; root backs up and copies
# the result.
copies = [e for e in events if e.startswith('step:cp ')]
assert len(copies) == 6, events
rendered = copies[0].split()[-1].rsplit('/', 1)[0]
expected = [
  f'step:cp {templates}/pacman-{channel}.conf {rendered}/pacman.conf',
  f'step:cp {templates}/mirrorlist-{channel} {rendered}/mirrorlist',
  'step:cp -f /etc/pacman.conf /etc/pacman.conf.bak',
  'step:cp -f /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.bak',
  f'step:cp -f {rendered}/pacman.conf /etc/pacman.conf',
  f'step:cp -f {rendered}/mirrorlist /etc/pacman.d/mirrorlist',
]
assert copies == expected, events
hook = events.index('step:omarchy-hook pre-refresh-pacman')
upgrade = 'step:pacman -Syyuu --noconfirm'
if channel in ('stable', 'rc'):
  # The -dev pair is edge's: an old build of it in a stable or rc repository is
  # left to the channel switch's swap.
  upgrade += ' --ignore omarchy-dev,omarchy-settings-dev'
transaction = events.index(upgrade)
assert events.index(expected[-1]) < hook < transaction, events
PY
done
pass "a refresh renders and copies the named channel, or the platform default when the current channel is unknown, then runs the hook and the upgrade"

for channel in stable dev; do
  reset_boundary
  SUDO_TEST_PLATFORM=x86 SUDO_TEST_CHANNEL=$channel refresh || fail "x86 refresh preserves $channel" "$(cat "$boundary_tmp/output")"
  grep -F "step:cp $templates/pacman-stable.conf " "$SUDO_TEST_LOG" >/dev/null ||
    fail "$channel refresh uses stable repositories" "$(events)"
  grep -F "step:cp $templates/mirrorlist-stable " "$SUDO_TEST_LOG" >/dev/null ||
    fail "$channel refresh uses stable mirrors" "$(events)"
done
pass "a refresh with no channel preserves stable, and uses stable for a linked dev checkout"

reset_boundary
SUDO_TEST_PLATFORM=x86 SUDO_TEST_CHANNEL=edge SUDO_TEST_CHANNEL_FAIL=1 refresh stable || fail "explicit stable overrides the current channel without detecting it"
grep -F "step:cp $templates/pacman-stable.conf " "$SUDO_TEST_LOG" >/dev/null ||
  fail "explicit stable overrides the current channel" "$(events)"
pass "an explicit channel overrides the current channel without querying it"

for channel in rc edge; do
  reset_boundary
  if SUDO_TEST_PLATFORM=x86 SUDO_TEST_CHANNEL=$channel refresh; then fail "x86 refuses current $channel without templates"; fi
  [[ -z $(events) ]] || fail "unsupported current channel changes nothing" "$(events)"
done
for channel in invalid failed; do
  reset_boundary
  if [[ $channel == "failed" ]]; then
    if SUDO_TEST_CHANNEL_FAIL=1 refresh; then fail "failed channel detection is refused"; fi
  else
    if SUDO_TEST_CHANNEL=$channel refresh; then fail "unexpected channel is refused"; fi
  fi
  [[ -z $(events) ]] || fail "failed channel detection changes nothing" "$(events)"
done
pass "unsupported, unexpected or failed current channel detection changes nothing"

reset_boundary
if refresh invalid; then fail "invalid explicit channel is refused"; fi
[[ -z $(events) ]] || fail "invalid explicit channel changes nothing" "$(events)"
pass "an invalid explicit channel changes nothing"

# A channel the platform has no template for, or a machine whose platform can't
# be told, stops before anything changes.
for channel in rc edge; do
  reset_boundary
  if SUDO_TEST_PLATFORM=x86 refresh "$channel"; then fail "x86: $channel is refused"; fi
  [[ -z $(events) ]] || fail "x86: $channel stops before anything" "$(events)"
  grep -q "Omarchy has no $channel channel for x86" "$boundary_tmp/output" || fail "the refusal says why" "$(cat "$boundary_tmp/output")"
done
cat >"$SUDO_TEST_ROOT/bin/omarchy-hw-platform" <<'STUB'
#!/bin/bash
exit 1
STUB
reset_boundary
if refresh stable; then fail "an unknown platform is refused"; fi
[[ -z $(events) ]] || fail "an unknown platform stops before anything" "$(events)"
pass "a channel without a template, or a machine whose platform can't be told, changes nothing"
