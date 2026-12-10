#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export OMARCHY_PATH="$ROOT"
export PATH="$ROOT/bin:$PATH"

base=$(sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "$ROOT/install/omarchy-base.packages")

fake_platform "$work/x86" x86
defaults=$(PATH="$work/x86/bin:$ROOT/bin:$PATH" omarchy-pkg-defaults)
[[ $defaults == "$(omarchy-pkg-defaults x86)" ]] || fail "the detected platform selects its own list"
printf '%s\n' "$defaults" >"$work/x86.packages"
grep -Fxq superwhisper-bin "$work/x86.packages" || fail "Superwhisper is a default package"
[[ -z $(sort "$work/x86.packages" | uniq -d) ]] || fail "each package is listed once"
[[ $defaults == "$base" ]] || fail "x86_64 installs exactly the base list"
[[ $defaults == "$(grep -v '^#' "$ROOT/install/omarchy-base.packages" | grep -v '^$')" ]] ||
  fail "x86_64 installs what omarchy-reinstall-pkgs read from the base list before"
pass "the default package set is the base list"

# Image builders written before the platform names settled pass generic.
[[ $(omarchy-pkg-defaults generic) == "$(omarchy-pkg-defaults x86)" ]] || fail "the old name generic composes the x86 set"
pass "the old platform name composes the same set"

for platform in aarch64 aarch64-apple riscv; do
  ! omarchy-pkg-defaults "$platform" 2>/dev/null || fail "$platform is refused"
done
failing_bin="$work/failing-bin"
mkdir -p "$failing_bin"
printf '#!/bin/bash\nexit 1\n' >"$failing_bin/omarchy-hw-platform"
chmod +x "$failing_bin/omarchy-hw-platform"
! PATH="$failing_bin:$ROOT/bin:$PATH" omarchy-pkg-defaults >/dev/null 2>&1 || fail "a platform the detector cannot tell is refused"
pass "an unknown or undetectable platform is refused"

# omarchy-reinstall-pkgs refreshes the default channel explicitly, then
# installs the default set; a failed refresh stops the reinstall.
mkdir -p "$work/stubs"
cat >"$work/stubs/omarchy-update-pacman" <<'SH'
#!/bin/bash
printf '%s\n' "$*" >>"$STUB_LOG"
SH
cat >"$work/stubs/omarchy-refresh-pacman" <<'SH'
#!/bin/bash
printf 'refresh %s\n' "$*" >>"$STUB_LOG"
[[ -z ${REFRESH_FAILS:-} ]]
SH
chmod +x "$work/stubs/"*

reinstall() {
  export STUB_LOG="$work/reinstall.log"
  : >"$STUB_LOG"
  PATH="$work/stubs:$work/x86/bin:$ROOT/bin:$PATH" omarchy-reinstall-pkgs >"$work/reinstall.out" 2>&1
}
reinstall || fail "reinstall completes" "$(cat "$work/reinstall.out")"
[[ $(head -n 1 "$STUB_LOG") == "refresh stable" ]] || fail "reinstall refreshes on stable" "$(cat "$STUB_LOG")"
expected="-Syu --noconfirm --ask 4 --needed $(tr '\n' ' ' <"$work/x86.packages")"
[[ $(tail -n 1 "$STUB_LOG") == "${expected% }" ]] || fail "reinstall installs the default set" "$(tail -n 1 "$STUB_LOG")"
pass "omarchy-reinstall-pkgs refreshes the stable channel and installs the default set"

if REFRESH_FAILS=1 reinstall; then
  fail "reinstall stops when the refresh fails"
fi
[[ $(cat "$STUB_LOG") == "refresh stable" ]] || fail "reinstall runs nothing after a failed refresh" "$(cat "$STUB_LOG")"
pass "omarchy-reinstall-pkgs stops when the refresh fails"

export STUB_LOG="$work/undetected.log"
: >"$STUB_LOG"
if PATH="$failing_bin:$work/stubs:$ROOT/bin:$PATH" omarchy-reinstall-pkgs >/dev/null 2>&1; then
  fail "reinstall stops when the platform cannot be told"
fi
! grep -q -- '--needed' "$STUB_LOG" || fail "reinstall installs nothing when the platform cannot be told" "$(cat "$STUB_LOG")"
pass "omarchy-reinstall-pkgs stops when the platform cannot be told"
