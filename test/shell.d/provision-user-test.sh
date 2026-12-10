#!/bin/bash

set -euo pipefail

source "$(dirname "$0")/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

mock_bin="$test_tmp/bin"
mkdir -p "$mock_bin" "$test_tmp/home" "$test_tmp/home/.hermes/profiles/james"

for command in xdg-user-dirs-update xdg-settings xdg-mime; do
  printf '#!/bin/bash\nprintf "%%s %%s\\n" "${0##*/}" "$*" >>"$TEST_COMMAND_LOG"\n' >"$mock_bin/$command"
done
export TEST_COMMAND_LOG=$test_tmp/commands.log
chmod +x "$mock_bin"/*

# Provisioning prepends $NOMARCHY_PATH/bin, which shadows a mock for anything
# Nomarchy ships, so the install suite is stubbed out at its path instead. The
# real one rethemes the session it runs in: hyprctl reload against the live
# compositor, gsettings against the live desktop, and a global Node install.
mkdir -p "$test_tmp/install/user"
: >"$test_tmp/install/user/all.sh"

HOME="$test_tmp/home" PATH="$mock_bin:$ROOT/bin:$PATH" NOMARCHY_PATH="$ROOT" \
  NOMARCHY_INSTALL="$test_tmp/install" bash "$ROOT/bin/nomarchy-provision-user" >/dev/null ||
  fail "nomarchy-provision-user finishes"

for skill in nomarchy diagnose-crash; do
  link="$test_tmp/home/.gemini/config/skills/$skill"
  [[ -L $link && $(readlink "$link") == "$ROOT/default/agents/skills/$skill" ]] ||
    fail "nomarchy-provision-user provisions the $skill skill for Antigravity"

  link="$test_tmp/home/.hermes/skills/$skill"
  [[ -L $link && $(readlink "$link") == "$ROOT/default/agents/skills/$skill" ]] ||
    fail "nomarchy-provision-user provisions the $skill skill for Hermes"

  link="$test_tmp/home/.hermes/profiles/james/skills/$skill"
  [[ -L $link && $(readlink "$link") == "$ROOT/default/agents/skills/$skill" ]] ||
    fail "nomarchy-provision-user provisions the $skill skill for a Hermes profile"
done

pass "nomarchy-provision-user provisions Antigravity and Hermes skills"

for dir in DOWNLOAD:Downloads PICTURES:Pictures VIDEOS:Videos DOCUMENTS:Documents MUSIC:Music; do
  grep -qxF "xdg-user-dirs-update --set ${dir%%:*} $test_tmp/home/${dir#*:}" "$TEST_COMMAND_LOG" ||
    fail "provisioning names the ${dir%%:*} folder in English" "$(cat "$TEST_COMMAND_LOG")"
done
for dir in Downloads Pictures Videos Documents Music; do
  [[ -d $test_tmp/home/$dir ]] || fail "provisioning creates the $dir folder it names"
done
pass "provisioning names the user folders in English before a first login in another language"

: >"$TEST_COMMAND_LOG"
mkdir -p "$test_tmp/home/.config"
printf 'XDG_DOWNLOAD_DIR="$HOME/下载"\n' >"$test_tmp/home/.config/user-dirs.dirs"
HOME="$test_tmp/home" PATH="$mock_bin:$ROOT/bin:$PATH" NOMARCHY_PATH="$ROOT" \
  NOMARCHY_INSTALL="$test_tmp/install" bash "$ROOT/bin/nomarchy-provision-user" --force >/dev/null ||
  fail "nomarchy-provision-user finishes again"
! grep -q -- '--set DOWNLOAD ' "$TEST_COMMAND_LOG" || fail "provisioning keeps a folder the user already named"
grep -q -- '--set PICTURES ' "$TEST_COMMAND_LOG" || fail "provisioning still names the folders the user has not"
pass "provisioning keeps a folder the user already named, in any language"

# Foreign programs written for Omarchy keep reading ~/.config/omarchy and
# ~/.local/state/omarchy; both follow the Nomarchy directories.
[[ -L $test_tmp/home/.config/omarchy && $(readlink "$test_tmp/home/.config/omarchy") == nomarchy && -d $test_tmp/home/.config/omarchy/ ]] ||
  fail "provisioning links ~/.config/omarchy to ~/.config/nomarchy" "$(ls -l "$test_tmp/home/.config" 2>&1)"
[[ -L $test_tmp/home/.local/state/omarchy && $(readlink "$test_tmp/home/.local/state/omarchy") == nomarchy && -d $test_tmp/home/.local/state/omarchy/ ]] ||
  fail "provisioning links ~/.local/state/omarchy to ~/.local/state/nomarchy" "$(ls -l "$test_tmp/home/.local/state" 2>&1)"
pass "provisioning links the Omarchy config and state directories to the Nomarchy ones"

bridge_home="$test_tmp/bridge-home"
mkdir -p "$bridge_home/.config/omarchy" "$bridge_home/.local/state"
echo keep >"$bridge_home/.config/omarchy/marker"
ln -s elsewhere "$bridge_home/.local/state/omarchy"
HOME="$bridge_home" PATH="$mock_bin:$ROOT/bin:$PATH" NOMARCHY_PATH="$ROOT" \
  NOMARCHY_INSTALL="$test_tmp/install" bash "$ROOT/bin/nomarchy-provision-user" >/dev/null ||
  fail "nomarchy-provision-user finishes beside existing Omarchy paths"
[[ -d $bridge_home/.config/omarchy && ! -L $bridge_home/.config/omarchy && $(cat "$bridge_home/.config/omarchy/marker") == keep ]] ||
  fail "provisioning leaves an existing ~/.config/omarchy directory alone"
[[ -L $bridge_home/.local/state/omarchy && $(readlink "$bridge_home/.local/state/omarchy") == elsewhere ]] ||
  fail "provisioning leaves an existing ~/.local/state/omarchy link alone"
pass "provisioning never touches an existing Omarchy path"
