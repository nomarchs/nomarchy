#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

# Factory reset's boot step through the real nomarchy-lifecycle-dispatch. On
# x86 the generic Limine UKI path runs and the boot-package entrypoints on disk
# never do. Subvolumes are directories, and cryptsetup is a slot-table fake.

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fake_platform "$tmp/x86" x86

# Load the production functions without self-elevation or the reset entrypoint.
awk '
  /^[a-z_]+\(\) \{/ { copying = 1 }
  copying { print }
  /^}/ { copying = 0 }
' "$ROOT/bin/nomarchy-system-factory-reset" >"$tmp/functions"

# The fake boot package: each entrypoint records its call, reset-commit its
# standard input, and reset-verify fails on request.
lifecycle=$tmp/lifecycle
mac_boot=$lifecycle/usr/lib/nomarchy/mac-boot
mkdir -p "$mac_boot"
for operation in reset-prepare reset-verify reset-commit reset-rollback; do
  cat >"$mac_boot/$operation" <<SH
#!/bin/bash
echo "$operation\${*:+ \$*}" >>"$tmp/calls"
[[ $operation != reset-commit ]] || cat >"$tmp/committed-key"
[[ ! -e $tmp/$operation-fail ]] || { echo "$operation: the fixture refuses" >&2; exit 1; }
SH
done
chmod 755 "$mac_boot"/*
chmod -R go-w "$lifecycle"

cat >"$tmp/reset" <<'SH'
#!/bin/bash
set -euo pipefail
source "$TMP/functions"
TOP_MNT=$TMP/top
ESP_MNT=$TMP/esp-mount
NEXT_NAME=@nomarchy-reset-next
PROVISIONING_DIR=/var/lib/nomarchy/provisioning
LOG_FILE=$TMP/reset.log
DISPATCH=${TEST_DISPATCH:-$ROOT/bin/nomarchy-lifecycle-dispatch}
RESET_BOOT=""
RESET_BOOT_ERROR=""
swap_done=0

gum() {
  if [[ $1 == "input" ]]; then
    printf '%s\n' "$CURRENT"
  elif [[ $1 == "style" ]]; then
    printf '%s\n' "${!#}" >>"$TMP/screen"
  fi
}
encrypted_install() { [[ -n $DEVICE ]]; }
luks_device() { echo "$DEVICE"; }
scrub_factory_accounts() { :; }
sanitize_factory_baseline() { :; }
install_provisioning_units() { :; }
systemd-id128() { printf '%032d\n' 7; }
sync() { :; }
mountpoint() { return 0; }
mount() { echo "mount $*" >>"$TMP/calls"; }
umount() { :; }
chroot() { echo "chroot ${*:2}" >>"$TMP/calls"; }
reset_limine_config() { echo "limine menu reset" >>"$TMP/calls"; }
verify_limine_hashes() { :; }

btrfs() {
  case "$1 $2" in
    "subvolume snapshot") cp -a "$3" "$4" ;;
    "subvolume delete") rm -rf "${!#}" ;;
    "subvolume show") return 1 ;;
  esac
}

mv() {
  if [[ -e $TMP/switch-fail && $1 == "$TOP_MNT/@" ]]; then
    echo "mv: the fixture refuses the switch" >&2
    return 1
  fi
  if [[ -e $TMP/activate-fail && $1 == "$TOP_MNT/$NEXT_NAME" ]]; then
    echo "mv: the fixture refuses the activation" >&2
    return 1
  fi
  if [[ -e $TMP/restore-fail && $1 == "$TOP_MNT"/@nomarchy-old-* ]]; then
    echo "mv: the fixture refuses the restore" >&2
    return 1
  fi
  command mv "$@"
}

# "<slot> <key>" per line.
cryptsetup() {
  local op=$1 key_file="" slot material next
  local -a args=()
  shift
  while (( $# )); do
    case $1 in
      --key-file) key_file=$2; shift 2 ;;
      --token-type) shift 2 ;;
      -*) shift ;;
      *) args+=("$1"); shift ;;
    esac
  done
  echo "cryptsetup $op" >>"$TMP/calls"
  case $op in
    open)
      material=$(cat "$key_file")
      if [[ -e $TMP/lookup-fail-once && $material != "$CURRENT" ]]; then
        rm "$TMP/lookup-fail-once"
        return 2
      fi
      slot=$(awk -v m="$material" '$2 == m { print $1; exit }' "$TMP/slots")
      [[ -n $slot ]] || return 2
      echo "Key slot $slot unlocked."
      ;;
    luksAddKey)
      material=$(cat "$key_file")
      awk -v m="$material" '$2 == m { found = 1 } END { exit !found }' "$TMP/slots" || return 2
      for (( next = 0; next < 32; next++ )); do
        awk '{ print $1 }' "$TMP/slots" | grep -qx "$next" || break
      done
      printf '%s %s\n' "$next" "$(cat "${args[1]}")" >>"$TMP/slots"
      ;;
    luksDump)
      echo "Keyslots:"
      awk '{ printf "  %s: luks2\n", $1 }' "$TMP/slots"
      ;;
    luksKillSlot)
      slot=${args[1]}
      awk -v s="$slot" '$1 != s' "$TMP/slots" >"$TMP/slots.next"
      command mv -f "$TMP/slots.next" "$TMP/slots"
      ;;
    *) return 1 ;;
  esac
}

case $MODE in
  owner) reset_boot_owner && echo "$RESET_BOOT" ;;
  reset)
    trap cleanup EXIT
    stage_full_reset
    ;;
esac
SH

current_password=owner-password
device=$tmp/luks-device

# A top-level Btrfs volume: the running root and a factory baseline whose ESP
# the generic path mounts from its fstab.
fixture() {
  rm -rf "$tmp/top" "$tmp/calls" "$tmp/screen" "$tmp/reset.log" "$tmp/committed-key" "$tmp"/*-fail
  mkdir -p "$tmp/top/@" "$tmp/top/@factory/etc" "$tmp/top/@factory/usr/bin" \
    "$tmp/top/@factory/usr/share/nomarchy/install/provisioning" "$tmp/top/@factory/boot"
  touch "$tmp/top/@/old-system" "$tmp/top/@factory/factory-system" "$tmp/esp" \
    "$tmp/top/@factory/usr/share/nomarchy/install/provisioning/nomarchy-provision-owner.service"
  printf '#!/bin/bash\n' >"$tmp/top/@factory/usr/bin/nomarchy-provision-owner"
  chmod +x "$tmp/top/@factory/usr/bin/nomarchy-provision-owner"
  printf '%s /boot vfat defaults 0 2\n' "$tmp/esp" >"$tmp/top/@factory/etc/fstab"
  : >"$device"
  printf '0 %s\n' "$current_password" >"$tmp/slots"
  : >"$tmp/reset.log"
}

run() {
  local mode=$1 platform=$2
  TMP=$tmp ROOT=$ROOT MODE=$mode CURRENT=$current_password DEVICE=${DEVICE-$device} TEST_DISPATCH=${TEST_DISPATCH:-} \
    NOMARCHY_LIFECYCLE_ROOT=$lifecycle PATH="$tmp/$platform/bin:$PATH" \
    bash "$tmp/reset" >"$tmp/out" 2>&1
}

activated() {
  [[ -e $tmp/top/@/factory-system && -f $tmp/top/@/var/lib/nomarchy/provisioning/pending ]] &&
    compgen -G "$tmp/top/@nomarchy-old-*/old-system" >/dev/null
}

untouched() {
  [[ -e $tmp/top/@/old-system && ! -e $tmp/top/@nomarchy-reset-next ]] && [[ $(cat "$tmp/slots") == "0 $current_password" ]]
}

# x86: the generic Limine UKI path, with boot-package entrypoints on disk that
# would record themselves if they ran.
fixture
run owner x86 && [[ $(cat "$tmp/out") == "generic" ]] || fail "x86: the reset boot step is generic" "$(cat "$tmp/out")"
run reset x86 || fail "x86: an encrypted reset stages" "$(cat "$tmp/out" "$tmp/reset.log")"
activated || fail "x86: the factory root is activated"
grep -qx 'chroot /usr/bin/limine-update' "$tmp/calls" || fail "x86: limine-update rebuilds the factory root's UKI" "$(cat "$tmp/calls")"
[[ -f $tmp/top/@/etc/nomarchy/provisioning.key && -f $tmp/top/@/etc/limine-entry-tool.d/99-nomarchy-provisioning-unlock.conf &&
  -f $tmp/top/@/etc/mkinitcpio.conf.d/99-nomarchy-provisioning-key.conf ]] || fail "x86: the UKI carries the reset's auto-unlock"
[[ $(awk 'NR == 2 { print $2 }' "$tmp/slots") == "$(cat "$tmp/top/@/var/lib/nomarchy/provisioning/luks-key")" ]] ||
  fail "x86: the throwaway slot opens with the staged key" "$(cat "$tmp/slots")"
! grep -q '^reset-' "$tmp/calls" || fail "x86: no boot-package entrypoint runs" "$(cat "$tmp/calls")"
pass "x86: dispatch is a no-op and the generic Limine UKI path resets the machine"

# A failed activation on the generic path puts the previous root back,
# restores its boot files on the ESP and revokes the throwaway slot.
fixture
touch "$tmp/activate-fail"
if run reset x86; then fail "x86: a failed activation fails the reset"; fi
untouched || fail "x86: a failed activation puts the previous root back and revokes the throwaway slot" "$(ls "$tmp/top"; cat "$tmp/slots")"
! grep -q '^reset-' "$tmp/calls" || fail "x86: a failed activation runs no boot-package entrypoint" "$(cat "$tmp/calls")"
grep -q 'the current root is back at @' "$tmp/screen" && grep -q "Restored this system's boot files" "$tmp/screen" ||
  fail "x86: a failed activation says the current root is back and its boot files restored" "$(cat "$tmp/screen")"
pass "x86: a failed activation puts the previous root back, restores its boot files and revokes the throwaway slot"

# A registration that left the reset operations optional and got only some of
# them would mix two boot paths: the reset refuses that too.
mkdir -p "$tmp/half"
cat >"$tmp/half/nomarchy-lifecycle-dispatch" <<SH
#!/bin/bash
[[ \$* != "--resolve reset-prepare" ]] || echo /usr/lib/nomarchy/mac-boot/reset-prepare
SH
chmod +x "$tmp/half/nomarchy-lifecycle-dispatch"
fixture
if TEST_DISPATCH=$tmp/half/nomarchy-lifecycle-dispatch run owner x86; then fail "a partial set of reset operations is refused"; fi
grep -q 'implements only some of the factory reset operations' "$tmp/out" || fail "a partial set of reset operations is explained" "$(cat "$tmp/out")"
pass "a boot package implementing only some of the reset operations is refused"
