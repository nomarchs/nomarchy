#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"
source "$SHELL_TEST_DIR/fixtures/sudo-boundary-test.sh"
copy_boundary_file bin/nomarchy-channel-set
copy_boundary_file bin/nomarchy-refresh-pacman
copy_boundary_file bin/nomarchy-apply-pacman
copy_boundary_file bin/nomarchy-update
export NOMARCHY_UPDATE_LOGGED=1

# Relocate the package root into the fixture, including the explicit handoff
# from the development checkout. All privileged operations remain stand-ins.
python3 - "$SUDO_TEST_ROOT/bin/nomarchy-channel-set" "$SUDO_TEST_ROOT" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
p.write_text(p.read_text().replace('/usr/share/nomarchy', sys.argv[2]))
PY

for command in nomarchy-dev-link nomarchy-dev-unlink nomarchy-state gum git; do
  cat >"$SUDO_TEST_ROOT/bin/$command" <<'STUB'
#!/bin/bash
set -euo pipefail
step=${0##*/}
printf 'step:%s %s\n' "$step" "$*" >>"$SUDO_TEST_LOG"
case "$step" in
  nomarchy-dev-link|nomarchy-dev-unlink) sudo /usr/bin/true ;;
  git)
    [[ $1 == "clone" ]] || exit 90
    /usr/bin/cp -a "$SUDO_TEST_ROOT" "${@: -1}"
    mkdir -p "${@: -1}/.git" "${@: -1}/shell"
    ;;
esac
STUB
  chmod +x "$SUDO_TEST_ROOT/bin/$command"
done

assert_channel_order() {
  python3 - "$SUDO_TEST_LOG" <<'PY'
import sys
events = open(sys.argv[1]).read().splitlines()
# The refresh hook runs before the transaction; the update it hands off to
# authorizes once up front for its own phases, post-update hook included.
hooks = [i for i, event in enumerate(events) if event.startswith('step:nomarchy-hook ')]
assert len(hooks) == 2, events
assert events[hooks[0]] == 'step:nomarchy-hook pre-refresh-pacman', events
assert events[hooks[1]] == 'step:nomarchy-hook post-update', events
transaction = next(i for i, event in enumerate(events) if event.startswith('step:pacman '))
# Keeping the packages installed calls pacman itself, so an older release
# can't strand it.
swap = events.index('sudo env NOMARCHY_UPDATE_PACMAN=1 pacman -S --needed --noconfirm nomarchy nomarchy-settings')
auth = events.index('sudo true', swap)
assert hooks[0] < transaction < swap < auth < hooks[1], events
PY
}

run_channel() {
  "$NOMARCHY_PATH/bin/nomarchy-channel-set" "$@" >"$boundary_tmp/output" 2>&1
}
for channel in stable dev; do
  reset_boundary
  run_channel "$channel" || fail "$channel failed" "$(<"$boundary_tmp/output")"
  assert_channel_order
  pass "$channel runs the refresh hook before the transaction and hands off to one update authorization"
done

# Dev refreshes from the linked checkout's own templates and keeps the
# packaged Nomarchy installed.
grep -Eq "^step:cp $SUDO_TEST_HOME/nomarchy/default/pacman/pacman.conf [^ ]+/pacman.conf\$" "$SUDO_TEST_LOG" ||
  fail "dev renders the checkout's template" "$(<"$SUDO_TEST_LOG")"
pass "dev refreshes from the checkout's templates"

for channel in rc edge ""; do
  reset_boundary
  if run_channel $channel; then fail "accepted '$channel'"; fi
  if grep -Eq '^step:|^sudo ' "$SUDO_TEST_LOG"; then fail "'$channel' was refused before any change" "$(<"$SUDO_TEST_LOG")"; fi
done
pass "rc, edge or no channel is refused before any change"

reset_boundary
required="$SUDO_TEST_HOME/nomarchy/bin/nomarchy-refresh-pacman"
mv "$required" "$boundary_tmp/saved-required"
if run_channel dev; then fail "an old checkout without its refresh was accepted"; fi
if grep -Eq '^step:nomarchy-(dev-link|state)|^sudo ' "$SUDO_TEST_LOG"; then
  fail "an incompatible dev checkout changed the system before rejection"
fi
grep -q 'Update the checkout before switching to dev' "$boundary_tmp/output" || fail "stale checkout rejection lacks recovery guidance"
mv "$boundary_tmp/saved-required" "$required"
pass "a stale dev checkout is rejected before linking or privileged work"

reset_boundary
NOMARCHY_PATH="$SUDO_TEST_HOME/nomarchy" run_channel stable || fail "leaving dev failed" "$(<"$boundary_tmp/output")"
assert_channel_order
grep -Fxq 'step:nomarchy-dev-unlink --no-reboot' "$SUDO_TEST_LOG" || fail "leaving dev did not unlink" "$(<"$SUDO_TEST_LOG")"
pass "leaving dev unlinks and hands off to the packaged update"

mkdir "$boundary_tmp/user tools"
cat >"$boundary_tmp/user tools/channel-user-tool" <<'STUB'
#!/bin/bash
printf 'user-tool:%s\n' "$*" >>"$SUDO_TEST_LOG"
STUB
chmod +x "$boundary_tmp/user tools/channel-user-tool"
for command in nomarchy-hook nomarchy-update-mise; do
  rm "$SUDO_TEST_ROOT/bin/$command"
  cat >"$SUDO_TEST_ROOT/bin/$command" <<'STUB'
#!/bin/bash
# The update's own phases run under its single authorization.
[[ ${1:-} == "pre-refresh-pacman" || -e $SUDO_TEST_CACHE ]] || exit 94
channel-user-tool "${0##*/}" "$@"
STUB
  chmod +x "$SUDO_TEST_ROOT/bin/$command"
done
reset_boundary
PATH="$boundary_tmp/user tools:$PATH" run_channel stable || fail "channel hooks lost the user's PATH" "$(<"$boundary_tmp/output")"
for event in 'nomarchy-hook post-update' 'nomarchy-update-mise' 'nomarchy-hook pre-refresh-pacman'; do
  grep -Fxq "user-tool:$event" "$SUDO_TEST_LOG" || fail "user PATH was not preserved for $event"
done
for command in nomarchy-hook nomarchy-update-mise; do
  ln -sfn test-step "$SUDO_TEST_ROOT/bin/$command"
done
pass "channel switching preserves user tools for both hooks and mise"

for step in pacman nomarchy-update-system-pkgs nomarchy-hook; do
  reset_boundary
  if SUDO_TEST_FAIL_STEP="$step" run_channel stable; then fail "$step failure was ignored"; fi
  if grep -q '^step:nomarchy-hook post-update$' "$SUDO_TEST_LOG"; then fail "$step failure reached the post-update hook"; fi
  pass "$step failure stops before the post-update hook"
done

# A terminal signals its whole foreground group, so the switch runs in a group
# of its own and the stand-in signals all of it, as Ctrl-C would.
for signal in HUP INT TERM; do
  reset_boundary
  cat >"$SUDO_TEST_ROOT/bin/nomarchy-dev-unlink" <<'STUB'
#!/bin/bash
sudo /usr/bin/true || exit 1
kill -s "$SUDO_TEST_CHANNEL_SIGNAL" 0
STUB
  if SUDO_TEST_CHANNEL_SIGNAL="$signal" setsid -w "$NOMARCHY_PATH/bin/nomarchy-channel-set" stable >"$boundary_tmp/output" 2>&1; then fail "$signal was ignored"; fi
  if grep -q '^step:nomarchy-hook post-update$' "$SUDO_TEST_LOG"; then fail "$signal reached the post-update hook"; fi
  pass "$signal stops the channel transition"
done
