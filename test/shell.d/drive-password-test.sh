#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

# nomarchy-drive-password against fake drives. findmnt and lsblk describe a
# system drive under / and a data drive, and blkid has the empty cache a user
# sees until root runs blkid in that boot; cryptsetup is either a slot-table fake
# or the real binary on file-backed volumes; a chpasswd fake shows the login and
# root passwords never change. Each cryptsetup call is a crash point, so a run
# can be killed after every step and rerun, like a power loss. A boot package's
# luks-slots entrypoint sits on disk, and the real nomarchy-lifecycle-dispatch, a
# no-op on x86, never runs it.

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

old_password=old-password
new_password='new pass:word'
recovery_key=recovery-passphrase
data_password=data-password
journal=$tmp/state/nomarchy/drive-password.state

mkdir -p "$tmp/bin" "$tmp/real" "$tmp/dev"

cat >"$tmp/crash.sh" <<'SH'
crash_point() {
  local count
  count=$(( $(cat "$TEST_TMP/steps") + 1 ))
  echo "$count" >"$TEST_TMP/steps"
  printf '%s %s\n' "$count" "$1" >>"$TEST_TMP/trace"
  if (( count == ${CRASH_AT:-0} )); then
    kill -9 "$TEST_PID"
    # An orphan outlives the script for a moment, like a cryptsetup child.
    if [[ -n ${CRASH_ORPHAN:-} ]]; then sleep 1; else kill -9 $$; fi
  fi
}
SH

cat >"$tmp/bin/blkid" <<'SH'
#!/bin/bash
exit 2
SH

cat >"$tmp/bin/findmnt" <<'SH'
#!/bin/bash
[[ $* == "-no SOURCE /" && -z ${TEST_FINDMNT_FAIL:-} ]] || exit 1
echo '/dev/mapper/root[/@]'
SH

cat >"$tmp/bin/lsblk" <<'SH'
#!/bin/bash
if [[ $1 == "-dno" && $2 == "UUID" ]]; then
  cat "$3.uuid"
  exit
fi
if [[ $* == "-nrpo NAME,FSTYPE" ]]; then
  echo "/dev/fake-disk "
  while IFS= read -r drive; do
    printf '%s crypto_LUKS\n/dev/mapper/%s btrfs\n' "$drive" "${drive##*/}"
  done <"$TEST_TMP/drives"
  exit
fi
[[ $* == "-nsrpo NAME,TYPE,FSTYPE /dev/mapper/root" ]] || exit 98
cat "$TEST_TMP/root-ancestry"
SH

cat >"$tmp/bin/nomarchy-drive-select" <<'SH'
#!/bin/bash
printf '%s\n' "$@" >"$TEST_TMP/offered"
cat "$TEST_TMP/select"
SH

cat >"$tmp/bin/gum" <<'SH'
#!/bin/bash
[[ $1 == "input" ]] || exit 97
printf '%s\n' "$*" >>"$TEST_TMP/prompts"
[[ -s $TEST_TMP/inputs ]] || exit 130
# Another key enrolled while the owner types the new password.
if [[ -n ${TEST_ENROLL_AT_PROMPT:-} && $* == *"$TEST_ENROLL_AT_PROMPT"* ]]; then
  printf '3\tlater-key\n' >>"$TEST_ENROLL_DEVICE.slots"
fi
head -n 1 "$TEST_TMP/inputs"
sed -i '1d' "$TEST_TMP/inputs"
SH

# Runs as the caller, closing every descriptor above stderr as sudo does.
cat >"$tmp/bin/sudo" <<'SH'
#!/bin/bash
printf '%s\n' "$*" >>"$TEST_TMP/sudo-calls"
for fd in /proc/$$/fd/*; do
  fd=${fd##*/}
  (( fd > 2 && fd != 255 )) && eval "exec $fd>&-" 2>/dev/null
done
exec "$@"
SH

cat >"$tmp/bin/chpasswd" <<'SH'
#!/bin/bash
source "$TEST_TMP/crash.sh"
IFS= read -r line
name=${line%%:*}
{
  grep -v "^$name	" "$TEST_TMP/accounts" || true
  printf '%s\t%s\n' "$name" "${line#*:}"
} >"$TEST_TMP/accounts.next"
mv -f "$TEST_TMP/accounts.next" "$TEST_TMP/accounts"
SH

# A LUKS1-style volume as a table of "slot<TAB>passphrase" lines next to the
# device: luksChangeKey adds the new key to a free slot, then removes the old,
# and luksKillSlot needs a key that opens another slot, as cryptsetup does.
cat >"$tmp/bin/cryptsetup" <<'SH'
#!/bin/bash
source "$TEST_TMP/crash.sh"

slot_of() {
  local slot key
  while IFS=$'\t' read -r slot key; do
    [[ $key == "$1" && $slot != "${2:-}" ]] && { echo "$slot"; return; }
  done <"$slots"
}

op=$1
shift
key_file="" token_type="" key_slot="" positional=()
while (( $# )); do
  case $1 in
    --key-file) key_file=$2; shift 2 ;;
    --token-type) token_type=$2; shift 2 ;;
    --key-slot) key_slot=$2; shift 2 ;;
    --pbkdf | --iter-time) shift 2 ;;
    -*) shift ;;
    *) positional+=("$1"); shift ;;
  esac
done
slots=${positional[0]}.slots
[[ -f $slots ]] || { echo "Device ${positional[0]} does not exist or access denied."; exit 4; }
if [[ $key_file == "-" ]]; then key=$(cat); elif [[ -n $key_file ]]; then key=$(cat "$key_file"); fi

[[ $op != "isLuks" ]] || exit 1
if [[ $op == "luksDump" ]]; then
  echo "Keyslots:"
  cut -f1 "$slots" | sed 's/^/  /; s/$/: luks2/'
  [[ -z ${TEST_TOKEN_SLOT:-} ]] || printf 'Tokens:\n  0: luks2-keyring\n\tKeyslot:    %s\n' "$TEST_TOKEN_SLOT"
  printf 'Digests:\n  0: pbkdf2\n'
  exit 0
fi

crash_point "cryptsetup $op"
[[ $op != "open" || -z ${TEST_OPEN_FAIL:-} ]] || exit 1
# An enrolled token unlocks its slot whatever key is given, unless the allowed
# token types exclude it, as with cryptsetup.
if [[ $op == "open" && -z $token_type && -n ${TEST_TOKEN_SLOT:-} ]]; then
  echo "Key slot $TEST_TOKEN_SLOT unlocked."
  exit 0
fi
target=""
[[ $op == "luksKillSlot" ]] && target=${positional[1]}
if [[ $op == "open" && -n $key_slot ]]; then
  grep -qxF "$key_slot"$'\t'"$key" "$slots" || { echo "No key available with this passphrase."; exit 2; }
  echo "Key slot $key_slot unlocked."
  exit 0
fi
slot=$(slot_of "$key" "$target")
[[ -n $slot ]] || { echo "No key available with this passphrase."; exit 2; }

case $op in
  open) echo "Key slot $slot unlocked." ;;
  luksChangeKey)
    [[ -z ${TEST_CHANGE_FAIL:-} ]] || exit 1
    for (( next = 0; next < 32; next++ )); do
      cut -f1 "$slots" | grep -qx "$next" || break
    done
    printf '%s\t%s\n' "$next" "$(cat "${positional[1]}")" >>"$slots"
    crash_point "new key added"
    [[ -z ${TEST_CHANGE_PARTIAL:-} ]] || exit 137
    awk -F'\t' -v s="$slot" '$1 != s' "$slots" >"$slots.next"
    mv -f "$slots.next" "$slots"
    crash_point "old key removed"
    ;;
  luksKillSlot)
    [[ -z ${TEST_KILL_FAIL:-} ]] || exit 1
    awk -F'\t' -v s="$target" '$1 != s' "$slots" >"$slots.next"
    mv -f "$slots.next" "$slots"
    crash_point "slot $target killed"
    ;;
  *) exit 1 ;;
esac
SH

# The real cryptsetup, keeping the command's KDF but at a fast cost, counting
# the same crash points.
cat >"$tmp/real/cryptsetup" <<'SH'
#!/bin/bash
source "$TEST_TMP/crash.sh"
args=()
while (( $# )); do
  case $1 in
    --iter-time) shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
if [[ ${args[0]} == "luksChangeKey" ]]; then
  if [[ " ${args[*]} " == *" argon2id "* ]]; then
    args+=(--pbkdf-force-iterations 4 --pbkdf-memory 32768)
  else
    args+=(--pbkdf-force-iterations 1000)
  fi
fi
[[ ${args[0]} == "luksDump" || ${args[0]} == "isLuks" ]] || crash_point "cryptsetup ${args[0]}"
[[ ${args[0]} != "open" || -z ${TEST_OPEN_FAIL:-} ]] || exit 1
status=0
"$REAL_CRYPTSETUP" "${args[@]}" || status=$?
if (( status == 0 )) && [[ ${args[0]} == "luksChangeKey" || ${args[0]} == "luksKillSlot" ]]; then
  crash_point "${args[0]} done"
fi
exit "$status"
SH

chmod +x "$tmp"/bin/* "$tmp/real/cryptsetup"

# A boot package's luks-slots, which would record its arguments if dispatch
# ever ran it.
fake_platform "$tmp/x86" x86
mkdir -p "$tmp/lifecycle/usr/lib/nomarchy/mac-boot"
cat >"$tmp/lifecycle/usr/lib/nomarchy/mac-boot/luks-slots" <<SH
#!/bin/bash
printf '%s\n' "\$*" >>"$tmp/slot-record"
SH
chmod 755 "$tmp/lifecycle/usr/lib/nomarchy/mac-boot/luks-slots"
chmod -R go-w "$tmp/lifecycle"

export TEST_TMP=$tmp NOMARCHY_PATH=$ROOT XDG_STATE_HOME=$tmp/state SUDO_USER=owner NOMARCHY_LIFECYCLE_ROOT=$tmp/lifecycle
base_path=$PATH
platform=x86

# The command's PATH for this backend on this platform fixture.
use() {
  backend=$1 platform=$2
  if [[ $backend == "fake" ]]; then
    export PATH="$tmp/$platform/bin:$tmp/bin:$ROOT/bin:$base_path"
  else
    export PATH="$tmp/$platform/bin:$tmp/real:$tmp/bin:$ROOT/bin:$base_path"
  fi
}
data=$tmp/dev/data

# The slot the key opens, or nothing.
opens() {
  local device=$1 key=$2 slot k
  if [[ $backend == "fake" ]]; then
    while IFS=$'\t' read -r slot k; do
      [[ $k == "$key" ]] && { echo "$slot"; return; }
    done <"$device.slots"
  else
    LC_ALL=C "$REAL_CRYPTSETUP" open --test-passphrase --verbose --key-file <(printf '%s' "$key") "$device" 2>&1 |
      grep -o 'Key slot [0-9]* unlocked' | grep -o '[0-9]*' || true
  fi
}

account() {
  awk -F'\t' -v n="$1" '$1 == n { print $2 }' "$tmp/accounts"
}

volume() {
  local device=$1 key=$2 extra=${3:-}
  echo "uuid-$(basename "$device")" >"$device.uuid"
  if [[ $backend == "fake" ]]; then
    : >"$device"
    printf '0\t%s\n' "$key" >"$device.slots"
    [[ -z $extra ]] || printf '1\t%s\n' "$extra" >>"$device.slots"
  else
    rm -f "$device"
    truncate -s 32M "$device"
    "$REAL_CRYPTSETUP" luksFormat -q --type "$backend" --pbkdf pbkdf2 --pbkdf-force-iterations 1000 "$device" <(printf '%s' "$key")
    if [[ -n $extra ]]; then
      "$REAL_CRYPTSETUP" luksAddKey --pbkdf pbkdf2 --pbkdf-force-iterations 1000 --key-file <(printf '%s' "$key") "$device" <(printf '%s' "$extra")
    fi
  fi
}

# / on the system drive, which also holds a recovery key; a data drive beside it.
fixture() {
  rm -rf "$tmp/state" "$tmp/output" "$tmp/trace" "$tmp/offered" "$tmp"/dev/* "$tmp/slot-record" "$tmp/record-fail" "$tmp/owner-slot" "$tmp/owner-query-fail" "$tmp/owner-query-garbage" "$tmp/owner-unrecorded"
  unset TEST_ENROLL_AT_PROMPT TEST_ENROLL_DEVICE TEST_OPEN_FAIL TEST_CHANGE_FAIL TEST_CHANGE_PARTIAL TEST_KILL_FAIL TEST_FINDMNT_FAIL TEST_TOKEN_SLOT CRASH_ORPHAN
  system=$tmp/dev/system
  recovery=${1-$recovery_key}
  volume "$system" "$old_password" "$recovery"
  volume "$data" "$data_password"
  printf 'owner\t%s\nroot\t%s\n' "$old_password" "$old_password" >"$tmp/accounts"
  printf '%s\n%s\n' "$system" "$data" >"$tmp/drives"
  printf '/dev/mapper/root crypt btrfs\n%s part crypto_LUKS\n/dev/fake-disk disk \n' "$system" >"$tmp/root-ancestry"
  echo "$system" >"$tmp/select"
  : >"$tmp/prompts"
  : >"$tmp/sudo-calls"
}

# One run of the command: an optional crash step, then answers for its prompts.
attempt() {
  local crash_at=$1
  shift
  if (( $# )); then printf '%s\n' "$@" >"$tmp/inputs"; else : >"$tmp/inputs"; fi
  echo 0 >"$tmp/steps"
  echo "$crash_at" >"$tmp/crash-at"
  : >"$tmp/trace"
  {
    CRASH_AT=$crash_at bash -c 'TEST_PID=$$ exec bash ${TEST_TRACE:+-x} "$0"' "$ROOT/bin/nomarchy-drive-password"
  } >>"$tmp/output" 2>&1
}

consistent() {
  local context=$1 password=$2 other=$old_password
  [[ $password == "$old_password" ]] && other=$new_password
  untouched_accounts "$context"
  [[ -n $(opens "$system" "$password") ]] || fail "$backend: $context: the disk opens with that password" "$(cat "$tmp/output")"
  [[ -z $(opens "$system" "$other") ]] || fail "$backend: $context: the other password no longer opens the disk" "$(cat "$tmp/trace" "$tmp/output")"
  [[ -z $recovery || -n $(opens "$system" "$recovery") ]] || fail "$backend: $context: the recovery key still opens the disk"
  [[ ! -e $journal ]] || fail "$backend: $context: the journal is gone" "$(cat "$journal")"
  recorded "$context" "$password"
}

# x86 records no slot and runs no extra sudo.
recorded() {
  local context=$1
  [[ ! -e $tmp/slot-record ]] && ! grep -q 'lifecycle-dispatch' "$tmp/sudo-calls" ||
    fail "$backend: x86: $context: no slot is recorded and no dispatch runs under sudo"
}

# The disk password never changes the login or root password.
untouched_accounts() {
  [[ $(account owner) == "$old_password" && $(account root) == "$old_password" ]] && ! grep -q 'chpasswd' "$tmp/sudo-calls" ||
    fail "$backend: $1: the login and root passwords stay as they were" "$(cat "$tmp/accounts" "$tmp/sudo-calls")"
}

said() {
  grep -Fq "$1" "$tmp/output" || fail "$backend: the command says: $1" "$(cat "$tmp/output")"
}

no_secrets() {
  local file
  for file in "$journal" "$tmp/sudo-calls" "$tmp/prompts"; do
    [[ -e $file ]] || continue
    ! grep -Fq -e "$old_password" -e "$new_password" -e "$recovery_key" -e "$data_password" "$file" ||
      fail "$backend: $1: $(basename "$file") holds no password" "$(cat "$file")"
  done
}

# Between runs the disk opens with the old or the new password, and the
# accounts never change.
recoverable() {
  local context=$1
  [[ -n $(opens "$system" "$old_password") || -n $(opens "$system" "$new_password") ]] ||
    fail "$backend: $context: the disk opens with the old or the new password" "$(cat "$tmp/trace")"
  untouched_accounts "$context"
  [[ ! -e $journal || $(stat -c %a "$journal") == "600" ]] || fail "$backend: $context: the journal is private"
  no_secrets "$context"
}

backends=(fake)
if REAL_CRYPTSETUP=$(command -v cryptsetup); then
  export REAL_CRYPTSETUP
  backends+=(luks2 luks1)
else
  skip "cryptsetup is not installed; skipping the file-backed volume runs"
fi

matrix=()
for backend in "${backends[@]}"; do
  matrix+=("$backend x86")
done

for run_spec in "${matrix[@]}"; do
  use $run_spec

  fixture
  attempt 0 "$old_password" "$new_password" "$new_password" || fail "$backend: changing the system disk password succeeds" "$(cat "$tmp/output")"
  consistent "uninterrupted" "$new_password"
  [[ $(opens "$data" "$data_password") == "0" ]] || fail "$backend: the data drive is untouched"
  ! grep -Fq 'login password' "$tmp/output" || fail "$backend: the command does not mention the login password" "$(cat "$tmp/output")"
  no_secrets "uninterrupted"
  total_steps=$(cat "$tmp/steps")
  (( total_steps >= 4 )) || fail "$backend: every change is a crash point" "$(cat "$tmp/trace")"
  pass "$backend: the system disk key changes and verifies, and the login and root passwords stay as they were"

  fixture
  if attempt 0 "not-the-password" "$new_password" "$new_password"; then fail "$backend: a wrong current password fails the command"; fi
  said "That password does not open $system."
  ! grep -q 'luksChangeKey\|chpasswd' "$tmp/sudo-calls" && [[ ! -e $journal ]] || fail "$backend: a wrong current password changes nothing"
  [[ -n $(opens "$system" "$old_password") && $(account owner) == "$old_password" ]] || fail "$backend: a wrong current password leaves the disk and accounts"
  pass "$backend: a wrong current password is refused before anything changes"

  fixture ""
  attempt 0 "$old_password" "$new_password" "$new_password" || fail "$backend: a single-slot system disk changes" "$(cat "$tmp/output")"
  consistent "single slot" "$new_password"
  pass "$backend: a disk with one key slot keeps it through the change"

  fixture
  echo "$data" >"$tmp/select"
  attempt 0 "$data_password" "$new_password" "$new_password" || fail "$backend: changing a data drive password succeeds" "$(cat "$tmp/output")"
  [[ -n $(opens "$data" "$new_password") && -z $(opens "$data" "$data_password") ]] || fail "$backend: the data drive takes the new password"
  untouched_accounts "data drive"
  [[ -n $(opens "$system" "$old_password") ]] || fail "$backend: a data drive change leaves the system disk alone"
  [[ ! -e $journal ]] || fail "$backend: a data drive change keeps no journal"
  pass "$backend: changing a non-root encrypted drive's password leaves the system disk alone"

  # Killed after each step, the owner runs the command again and answers with a
  # password that opens the disk now: the new one, or the old one while it still
  # works. Each rerun is itself killed after each of its steps until one finishes.
  for (( step = 1; step <= total_steps; step++ )); do
    for answer in "$new_password" "$old_password"; do
      fixture
      if attempt "$step" "$old_password" "$new_password" "$new_password"; then fail "$backend: the run is killed at step $step"; fi
      point=$(sed -n "${step}p" "$tmp/trace")
      recoverable "killed after '$point'"
      if [[ ! -e $journal ]]; then
        if [[ -n $(opens "$system" "$new_password") ]]; then
          consistent "killed after '$point'" "$new_password"
        else
          consistent "killed after '$point'" "$old_password"
        fi
        continue
      fi
      [[ -n $(opens "$system" "$answer") ]] || continue
      if grep -qx 'phase=record' "$journal" && [[ $answer == "$old_password" ]]; then
        if attempt 0 "$answer"; then fail "$backend: after '$point' a confirmed change refuses the old password"; fi
        [[ -e $journal ]] || fail "$backend: after '$point' a refused rerun keeps the journal"
        answer=$new_password
      fi
      # A rerun that finds both keys (killed between luksChangeKey's two header
      # updates) asks for the new password, and the old one when it was given
      # the new, before it removes either slot.
      for (( again = 1; ; again++ )); do
        status=0
        attempt "$again" "$answer" "$new_password" "$old_password" || status=$?
        (( status == 0 )) && break
        (( status == 137 )) || fail "$backend: the rerun after '$point' finishes" "$(cat "$tmp/output")"
        recoverable "rerun after '$point' killed at step $again"
      done
      consistent "rerun with $answer after '$point'" "$answer"
      no_secrets "rerun after '$point'"
    done
  done
  pass "$backend $platform: killed after each of $total_steps steps, and each rerun after each of its own, the disk ends on one password and the accounts never change"
done

use fake x86

fixture
printf '%s\n%s\n%s\n' "$system" "$data" "$data" >"$tmp/drives"
attempt 0 "$old_password" "$new_password" "$new_password" || fail "a fresh boot finds the system disk without a blkid cache" "$(cat "$tmp/output")"
[[ $(cat "$tmp/offered") == "$system"$'\n'"$data" ]] || fail "each LUKS drive lsblk names is offered once" "$(cat "$tmp/offered")"
consistent "fresh boot" "$new_password"
pass "before root has run blkid, every LUKS drive is offered once and the system disk changes"

fixture
printf '5\t%s\n' tpm-sealed-key >>"$system.slots"
export TEST_TOKEN_SLOT=5
if attempt 0 "not-the-password" "$new_password" "$new_password"; then fail "an enrolled token does not stand in for the current password"; fi
said "That password does not open $system."
attempt 0 "$old_password" "$new_password" "$new_password" || fail "a disk with an enrolled token changes its password" "$(cat "$tmp/output")"
consistent "beside an enrolled token" "$new_password"
[[ $(opens "$system" tpm-sealed-key) == "5" ]] || fail "the token's slot is left alone"
pass "an enrolled token never answers for a password, and its slot is left alone"

fixture
export TEST_CHANGE_FAIL=1
if attempt 0 "$old_password" "$new_password" "$new_password"; then fail "a failed luksChangeKey fails the command"; fi
[[ -n $(opens "$system" "$old_password") && ! -e $journal ]] || fail "a failed luksChangeKey leaves the disk and no journal"
said "The disk password did not change."
pass "a failed LUKS change leaves the disk on its old password"

fixture
export TEST_CHANGE_PARTIAL=1
attempt 0 "$old_password" "$new_password" "$new_password" || fail "a luksChangeKey that dies after adding the new key is finished" "$(cat "$tmp/output")"
consistent "luksChangeKey died after adding the new key" "$new_password"
pass "a luksChangeKey that dies between keys has its old key retired"

fixture
export TEST_CHANGE_PARTIAL=1 TEST_KILL_FAIL=1
if attempt 0 "$old_password" "$new_password" "$new_password"; then fail "a failed retirement fails the command"; fi
[[ -e $journal ]] || fail "a failed retirement keeps the journal"
unset TEST_CHANGE_PARTIAL TEST_KILL_FAIL
if attempt 0 "$recovery_key"; then fail "an unconfirmed change refuses the recovery key"; fi
said "That password does not finish the change"
[[ -e $journal && -n $(opens "$system" "$recovery_key") ]] || fail "refusing the recovery key changes nothing"
attempt 0 "$new_password" "$new_password" "$old_password" || fail "the rerun retires the old key and finishes" "$(cat "$tmp/output")"
consistent "rerun after a failed retirement" "$new_password"
pass "before the change is confirmed a rerun refuses the recovery key and retires the old key"

fixture
export TEST_CHANGE_PARTIAL=1 TEST_KILL_FAIL=1
attempt 0 "$old_password" "$new_password" "$new_password" || true
unset TEST_CHANGE_PARTIAL TEST_KILL_FAIL
attempt 0 "$old_password" "$new_password" || fail "the rerun with the old password rolls back" "$(cat "$tmp/output")"
consistent "rollback with the old password" "$old_password"
pass "a rerun with the old password removes the half-added new key"

# With both keys on the disk, the added slot is only removed or kept once the
# new password opens it and the old password the old slot: a wrong new password
# removes nothing.
fixture
export TEST_CHANGE_PARTIAL=1 TEST_KILL_FAIL=1
attempt 0 "$old_password" "$new_password" "$new_password" || true
unset TEST_CHANGE_PARTIAL TEST_KILL_FAIL
# Each case's answers stay whole (the new password has a space in it), and
# each case is judged on its own output and prompts.
for c in 1 2 3; do
  case $c in
    1) answers=("$old_password" not-the-new-one) ;;
    2) answers=("$new_password" not-the-new-one "$old_password") ;;
    3) answers=("$new_password" "$new_password" not-the-old-one) ;;
  esac
  : >"$tmp/output"
  : >"$tmp/prompts"
  if attempt 0 "${answers[@]}"; then fail "a rerun with both keys refuses unconfirmed passwords: case $c"; fi
  grep -q 'New encryption password you chose for this change' "$tmp/prompts" ||
    fail "a rerun with both keys asks to confirm the added slot: case $c" "$(cat "$tmp/prompts" "$tmp/output")"
  if (( c == 3 )); then
    said "The new password opens key slot 2, but the old password didn't open slot 0, so no key is removed."
    said "Check that you typed the old password correctly"
  else
    said "Those passwords don't show that slot 2 holds this change's new password, so no key is removed."
    said "Settle it by hand"
  fi
  [[ -e $journal && -n $(opens "$system" "$old_password") && -n $(opens "$system" "$new_password") ]] ||
    fail "a rerun with unconfirmed passwords removes neither key: case $c" "$(cat "$tmp/output")"
done
pass "with both keys on the disk, a rerun removes neither until both passwords confirm the added slot"

fixture
export TEST_OPEN_FAIL=1
if attempt 0 "$old_password" "$new_password" "$new_password"; then fail "a disk that cannot be checked fails the command"; fi
said "Could not check the password against $system."
! grep -q 'luksChangeKey' "$tmp/sudo-calls" && [[ ! -e $journal ]] || fail "a disk that cannot be checked is not changed"
pass "the current password is checked before anything changes"

fixture
attempt 0 "$old_password" "$new_password" "$new_password"
change_step=$(grep -n 'cryptsetup luksChangeKey' "$tmp/trace" | cut -d: -f1)
fixture
export CRASH_ORPHAN=1
attempt "$change_step" "$old_password" "$new_password" "$new_password" || true
unset CRASH_ORPHAN
if attempt 0 "$old_password"; then fail "a rerun waits for a luksChangeKey the killed run left behind"; fi
attempt 0 "$new_password" || fail "the rerun finishes after the orphaned change" "$(cat "$tmp/output")"
consistent "orphaned luksChangeKey" "$new_password"
pass "a luksChangeKey that outlives its run finishes before the rerun reads the disk"

# A change that stopped before luksChangeKey added nothing, so a key enrolled
# before the rerun (a recovery key, with cryptsetup luksAddKey) is not the
# change's, though it sits where the change's key would. Whichever password
# the rerun gets, the new password doesn't open that slot, so it removes
# neither that key nor the old password's slot.
for answer in "$old_password" later-key; do
  fixture
  attempt "$change_step" "$old_password" "$new_password" "$new_password" || true
  [[ -e $journal && -z $(opens "$system" "$new_password") ]] || fail "the change stops before its key is added" "$(cat "$tmp/trace")"
  printf '2\tlater-key\n' >>"$system.slots"
  if attempt 0 "$answer" "$new_password" "$old_password"; then fail "a rerun with $answer leaves a key enrolled after the change stopped to the owner"; fi
  said "Settle it by hand"
  [[ -e $journal && $(opens "$system" later-key) == "2" && $(opens "$system" "$old_password") == "0" && -n $(opens "$system" "$recovery_key") ]] ||
    fail "a rerun with $answer removes no key" "$(cat "$tmp/sudo-calls" "$tmp/output")"
  ! grep -q 'luksKillSlot' "$tmp/sudo-calls" || fail "a rerun with $answer kills no slot" "$(cat "$tmp/sudo-calls")"
done
pass "a rerun never removes a key enrolled after a change that stopped before adding its own"

# luksChangeKey killed after rewriting the old slot's key and before its last
# header update leaves the old slot listed but opened by nothing, and the new
# key in the added slot. The rerun removes nothing and says the old slot is
# safe to remove; once the owner removes it, the rerun finishes on the new key.
fixture
attempt "$change_step" "$old_password" "$new_password" "$new_password" || true
awk -F'\t' -v OFS='\t' '$1 == 0 { $2 = "overwritten" } 1' "$system.slots" >"$system.slots.next" && mv -f "$system.slots.next" "$system.slots"
printf '2\t%s\n' "$new_password" >>"$system.slots"
if attempt 0 "$new_password" "$new_password" "$old_password"; then fail "a rerun with the old slot rewritten removes nothing"; fi
said "The new password opens key slot 2, but the old password didn't open slot 0"
said "remove it (sudo cryptsetup luksKillSlot $system 0)"
! grep -q 'luksKillSlot' "$tmp/sudo-calls" && grep -q '^0'$'\t' "$system.slots" && [[ -e $journal ]] ||
  fail "a rerun with the old slot rewritten kills no slot and keeps the journal" "$(cat "$tmp/sudo-calls")"
awk -F'\t' '$1 != 0' "$system.slots" >"$system.slots.next" && mv -f "$system.slots.next" "$system.slots"
attempt 0 "$new_password" || fail "the rerun finishes once the rewritten slot is removed" "$(cat "$tmp/output")"
consistent "rewritten old slot removed by hand" "$new_password"
pass "a rerun with the old slot rewritten says how to check it before removing it, then finishes once it is gone"

fixture
printf '/dev/mapper/root crypt btrfs\n%s part \n/dev/fake-disk disk \n' "$system" >"$tmp/root-ancestry"
if attempt 0 "$old_password" "$new_password" "$new_password"; then fail "a crypt layer without a named LUKS partition fails"; fi
said "Could not tell which drive holds the system."
! grep -q 'luksChangeKey' "$tmp/sudo-calls" || fail "an unresolved crypt layer changes nothing"
pass "a crypt layer whose LUKS partition cannot be named fails closed"

fixture
mkdir -p "${journal%/*}"
printf 'uuid=uuid-system\nold_slot=0\nslots=\nphase=luks\n' >"$journal"
if attempt 0 "$recovery_key"; then fail "a journal without slots refuses to finish"; fi
said "is unreadable"
[[ -e $journal && -n $(opens "$system" "$old_password") ]] || fail "an unreadable journal changes nothing"
pass "a journal without its slot list is refused rather than trusted"

fixture
export TEST_CHANGE_PARTIAL=1 TEST_KILL_FAIL=1
attempt 0 "$old_password" "$new_password" "$new_password" || true
unset TEST_CHANGE_PARTIAL TEST_KILL_FAIL
printf '3\tlater-key\n' >>"$system.slots"
if attempt 0 "$new_password"; then fail "a disk that gained two slots refuses to finish"; fi
said "changed since the interrupted change"
[[ -e $journal && -n $(opens "$system" "later-key") && -n $(opens "$system" "$old_password") ]] || fail "a disk that gained two slots is left alone"
pass "a rerun never removes a slot enrolled after the interrupted change"

fixture
mkdir -p "${journal%/*}"
exec {held}>"${journal%/*}/drive-password.lock"
flock -n "$held"
if attempt 0 "$old_password" "$new_password" "$new_password"; then fail "a second run waits for the first"; fi
exec {held}>&-
grep -Fq 'Another drive password change is running.' "$tmp/output" && ! grep -q 'luksChangeKey' "$tmp/sudo-calls" ||
  fail "a second run changes nothing while another holds the lock"
pass "two runs never interleave"

fixture
export TEST_TRACE=1
attempt 0 "$old_password" "$new_password" "$new_password" || fail "a traced run succeeds" "$(cat "$tmp/output")"
unset TEST_TRACE
! grep -Fq -e "$old_password" -e "$new_password" "$tmp/output" || fail "tracing never shows a password" "$(cat "$tmp/output")"
pass "bash -x does not trace passwords"

fixture
printf '/dev/mapper/root lvm btrfs\n/dev/mapper/cryptlvm crypt LVM2_member\n%s part crypto_LUKS\n/dev/fake-disk disk \n' "$system" >"$tmp/root-ancestry"
attempt 0 "$old_password" "$new_password" "$new_password" || fail "an LVM-on-LUKS system disk changes" "$(cat "$tmp/output")"
consistent "LVM on LUKS" "$new_password"
pass "the system disk is found beneath an LVM volume group"

fixture
printf '/dev/mapper/root part ext4\n/dev/fake-disk disk \n' >"$tmp/root-ancestry"
echo "$data" >"$tmp/drives"
attempt 0 "$data_password" "$new_password" "$new_password" || fail "an unencrypted root still changes a data drive" "$(cat "$tmp/output")"
[[ -n $(opens "$data" "$new_password") ]] || fail "an unencrypted root still changes the data drive"
untouched_accounts "unencrypted root"
pass "with / unencrypted, every encrypted drive changes alone"

fixture
mkdir -p "${journal%/*}"
printf 'uuid=uuid-elsewhere\nphase=record\nslot=0\n' >"$journal"
attempt 0 "$old_password" "$new_password" "$new_password" || fail "a journal for another disk does not block a change" "$(cat "$tmp/output")"
consistent "stale journal" "$new_password"
pass "a journal for a disk that is not / is dropped"

fixture
if attempt 0 "$old_password" ""; then fail "an empty password is refused"; fi
said "Password cannot be empty."
if attempt 0 "$old_password" "secret123" "*"; then fail "a mismatched confirmation is refused"; fi
said "Passwords do not match."
if attempt 0 "$old_password" "$old_password" "$old_password"; then fail "the current password is refused as the new one"; fi
said "The new password is the current one."
! grep -q 'luksChangeKey\|chpasswd' "$tmp/sudo-calls" && [[ ! -e $journal ]] ||
  fail "refused passwords change nothing"
pass "drive password rejects empty, mismatched and unchanged passphrases before changing anything"

# A change interrupted part way is finished from the one slot the password
# opened, so a system disk whose password is in two slots is refused before
# anything changes: the other copy would outlive the change.
use fake x86
fixture "$old_password"
if attempt 0 "$old_password" "$new_password" "$new_password"; then fail "a password in two slots is refused"; fi
said "That password also opens key slot 1 on $system"
said "The system disk password did not change."
! grep -q 'luksChangeKey' "$tmp/sudo-calls" && [[ ! -e $journal ]] || fail "a password in two slots changes nothing"
[[ $(opens "$system" "$old_password") == "0" ]] && grep -qxF $'1\t'"$old_password" "$system.slots" || fail "both copies are left as they were"
pass "a system disk whose password opens two key slots is refused before anything changes"

# A change journaled by an earlier version did not check the old password for
# other slots. With other slots on the disk a copy of it may have outlived the
# change, and no password entered now can show whose slot is whose, so it is
# left for the owner to settle by hand, in every phase. With one slot it settles.
for legacy_phase in luks record accounts; do
  fixture ""
  printf '0\t%s\n2\t%s\n' "$new_password" "$old_password" >"$system.slots"
  mkdir -p "${journal%/*}"
  printf 'uuid=uuid-system\nold_slot=0\nslots=0,2\nslot=0\nphase=%s\n' "$legacy_phase" >"$journal"
  if attempt 0 "$new_password" "$old_password"; then fail "an earlier version's $legacy_phase change on a disk with other slots is not settled"; fi
  said "may still hold a copy of the old password"
  said "Settle it by hand"
  ! grep -q 'luksKillSlot\|luksChangeKey' "$tmp/sudo-calls" && [[ -e $journal && -n $(opens "$system" "$old_password") ]] ||
    fail "an earlier version's $legacy_phase change is left as it was" "$(cat "$tmp/sudo-calls")"
done
fixture ""
printf '0\t%s\n' "$new_password" >"$system.slots"
mkdir -p "${journal%/*}"
printf 'uuid=uuid-system\nold_slot=0\nslots=0\nphase=luks\n' >"$journal"
attempt 0 "$new_password" || fail "an earlier version's change on a one-slot disk settles" "$(cat "$tmp/output")"
[[ ! -e $journal && $(opens "$system" "$new_password") == "0" ]] || fail "the one-slot change is settled"
pass "an earlier version's interrupted change is left to the owner when other slots remain, and settles on a one-slot disk"

# The new key's slot is how the change is followed, so a new password that
# already opens a slot (another key on the disk) is refused.
fixture
if attempt 0 "$old_password" "$recovery_key" "$recovery_key"; then fail "a new password that opens a slot already is refused"; fi
said "That password already opens a key slot on $system. Choose another."
! grep -q 'luksChangeKey' "$tmp/sudo-calls" && [[ ! -e $journal ]] || fail "an enrolled new password changes nothing"
echo "$data" >"$tmp/select"
volume "$data" "$data_password" "$new_password"
if attempt 0 "$data_password" "$new_password" "$new_password"; then fail "a data drive refuses a new password it already has"; fi
said "That password already opens a key slot on $data. Choose another."
pass "a new password that already opens a key slot is refused, on the system disk and data drives"
