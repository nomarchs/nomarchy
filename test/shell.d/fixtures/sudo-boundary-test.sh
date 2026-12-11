#!/bin/bash

# Test the real orchestration with fixed privileged paths redirected to harmless
# stand-ins. No host sudo, package transaction, namespace root, or exploit runs.
boundary_tmp=$(mktemp -d)
trap 'rm -rf "$boundary_tmp"' EXIT
export SUDO_TEST_ROOT="$boundary_tmp/nomarchy"
export SUDO_TEST_LOG="$boundary_tmp/events"
export SUDO_TEST_CACHE="$boundary_tmp/cache"
export NOMARCHY_PATH="$SUDO_TEST_ROOT"
export SUDO_TEST_HOME="$boundary_tmp/home"
# The machine the render reads its region marker from. It starts global; a test
# writes etc/nomarchy/region here to model a regional install, never the host's.
export SUDO_TEST_TARGET="$boundary_tmp/target"
export NOMARCHY_REGION_FILE="$SUDO_TEST_TARGET/etc/nomarchy/region"
mkdir -p "$SUDO_TEST_HOME" "$SUDO_TEST_TARGET/etc"
mkdir -p "$SUDO_TEST_ROOT/bin" "$SUDO_TEST_ROOT/mock" "$SUDO_TEST_ROOT/default"
: >"$SUDO_TEST_LOG"

copy_boundary_file() {
  python3 - "$ROOT" "$SUDO_TEST_ROOT" "$1" <<'PY'
import sys
from pathlib import Path
source, target, name = map(Path,sys.argv[1:])
p=target/name
p.parent.mkdir(parents=True,exist_ok=True)
s=(source/name).read_text().replace('$HOME', '$SUDO_TEST_HOME')
for command in ['sudo','pkexec','pacman','nomarchy-pkg-missing','systemd-inhibit','setpriv','snapper']:
 s=s.replace('/usr/bin/'+command, str(target/'mock'/command))
s=s.replace('PATH=/usr/bin:/usr/sbin:/bin:/sbin', 'PATH="'+str(target/'bin')+':/usr/bin:/usr/sbin:/bin:/sbin"')
if name.name == 'nomarchy-apply-pacman':
 render_target='target="${3:-/}"'
 assert s.count(render_target)==1, 'render target lookup moved'
 s=s.replace(render_target, 'target="${3:-$SUDO_TEST_TARGET}"')
p.write_text(s)
p.chmod((source/name).stat().st_mode & 0o777)
PY
}

copy_boundary_file bin/nomarchy-security-functions
copy_boundary_file bin/nomarchy-update-pacman
# A refresh renders the pacman templates; the copy itself is a stand-in.
cp -r "$ROOT/default/pacman" "$SUDO_TEST_ROOT/default/"

# Commands that ask for the platform get x86 unless a test says otherwise, so
# no test reads the host's hardware.
cat >"$SUDO_TEST_ROOT/bin/nomarchy-hw-platform" <<'STUB'
#!/bin/bash
echo "${SUDO_TEST_PLATFORM:-x86}"
STUB
chmod +x "$SUDO_TEST_ROOT/bin/nomarchy-hw-platform"

cat >"$SUDO_TEST_ROOT/mock/sudo" <<'STUB'
#!/bin/bash
set -euo pipefail
printf 'sudo' >>"$SUDO_TEST_LOG"
printf ' %q' "$@" >>"$SUDO_TEST_LOG"
printf '\n' >>"$SUDO_TEST_LOG"
if [[ ${1:-} == "-k" || ${1:-} == "-K" ]]; then
  /usr/bin/rm -f "$SUDO_TEST_CACHE"
  exit 0
fi
if [[ ${1:-} == "-n" && ! -e $SUDO_TEST_CACHE ]]; then
  # Non-interactive sudo cannot authenticate without a cached credential.
  exit 1
fi
[[ ${SUDO_TEST_SUDO_FAIL:-0} != "1" ]] || exit 1
# A password given once stays good for the rest of the timeout.
touch "$SUDO_TEST_CACHE"
background=0
while (( $# )); do
  case "$1" in
    -n) shift ;;
    -b) background=1; shift ;;
    -v) exit 0 ;;
    -u|--user) shift 2 ;;
    --) shift; break ;;
    *) break ;;
  esac
done
(( $# )) || exit 0
if (( background )); then
  "$@" &
else
  "$@"
fi
STUB
chmod +x "$SUDO_TEST_ROOT/mock/sudo"
# The commands call sudo and their helpers by name from the caller's PATH. Put
# the stand-ins first so no test can ever reach the host's sudo or commands.
ln -s ../mock/sudo "$SUDO_TEST_ROOT/bin/sudo"
export PATH="$SUDO_TEST_ROOT/bin:$PATH"

cat >"$SUDO_TEST_ROOT/bin/test-step" <<'STUB'
#!/bin/bash
set -euo pipefail
step=${0##*/}
printf 'step:%s %s\n' "$step" "$*" >>"$SUDO_TEST_LOG"
if [[ $step == "systemd-run" ]]; then
  # nomarchy-update-pacman registers the transaction as a PID 1 scope on booted
  # hosts. Run the wrapped command in place so the pacman step still executes.
  while (( $# )) && [[ $1 == -* ]]; do shift; done
  exec "$@"
fi
# nomarchy update shares one authorization with its post-update hook, mise and
# AUR builds, so none of them prompts again.
if [[ $step == "nomarchy-hook" && ${1:-} == "post-update" ]] || [[ $step == "nomarchy-update-mise" || $step == "yay" ]]; then
  [[ -e $SUDO_TEST_CACHE ]] || exit 94
fi
if [[ ${SUDO_TEST_FAIL_STEP:-} == "$step" ]]; then
  # Model a misbehaving child failing. This never invokes real sudo.
  exit 17
fi
if [[ ${SUDO_TEST_SIGNAL_STEP:-} == "$step" ]]; then
  kill -TERM "$PPID"
  exit 0
fi
case "$step" in
  nomarchy-update-system-pkgs|nomarchy-update-keyring|nomarchy-snapshot)
    sudo /usr/bin/true
    ;;
esac
STUB
chmod +x "$SUDO_TEST_ROOT/bin/test-step"
for step in nomarchy-update-lock nomarchy-update-requires-free-space nomarchy-update-confirm nomarchy-update-pkg-prune nomarchy-snapshot nomarchy-update-stay-awake nomarchy-update-dev nomarchy-update-boot nomarchy-update-keyring nomarchy-update-system-pkgs nomarchy-migrate nomarchy-hook nomarchy-update-aur-pkgs nomarchy-update-mise nomarchy-update-orphan-pkgs nomarchy-update-analyze-logs nomarchy-shell nomarchy-update-restart nomarchy-pkg-aur-accessible nomarchy-notification-dismiss nomarchy-restart-shell pacman systemd-run cp yay; do
  ln -s test-step "$SUDO_TEST_ROOT/bin/$step"
done
ln -s ../bin/test-step "$SUDO_TEST_ROOT/mock/pacman"

reset_boundary() {
  : >"$SUDO_TEST_LOG"
  /usr/bin/rm -f "$SUDO_TEST_CACHE"
  unset SUDO_TEST_FAIL_STEP SUDO_TEST_SIGNAL_STEP SUDO_TEST_SUDO_FAIL SUDO_TEST_PLATFORM
}
