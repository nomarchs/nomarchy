# Image builds and the hardware setup they defer to the machine's first boot.
# Sourced by nomarchy-apply-hardware and nomarchy-provision-hardware; no shebang.
#
# An image is built away from the machine it will run on, so hardware setup
# during the build would describe the builder, not the target. The builder
# declares the build in a root-owned manifest before it runs
# nomarchy-apply-system in the image root:
#
#   /var/lib/nomarchy/image/target
#     format=1
#     platform=x86
#
# While it exists, nomarchy-apply-hardware queues each hardware leaf in
# /var/lib/nomarchy/image/deferred-steps instead of running it, and arms
# nomarchy-provision-hardware.service. On the machine's first boot that service,
# or the platform's own first boot, retires the manifest (to target.booted) and
# runs the queue on the real hardware. Unknown manifest keys are ignored so the
# format can grow.
#
# Root always uses the fixed paths. Only a non-root test may move them under
# NOMARCHY_IMAGE_ROOT, so no environment variable can make a live system defer,
# skip or replay its hardware setup.

nomarchy_image_init() {
  if (( EUID == 0 )); then
    nomarchy_image_root=""
  elif [[ -n ${NOMARCHY_IMAGE_ROOT:-} ]]; then
    nomarchy_image_root=$NOMARCHY_IMAGE_ROOT
  else
    echo "Error: image setup state is root-owned; run as root" >&2
    return 1
  fi

  nomarchy_image_dir=$nomarchy_image_root/var/lib/nomarchy/image
  nomarchy_image_manifest=$nomarchy_image_dir/target
  nomarchy_image_queue=$nomarchy_image_dir/deferred-steps
  nomarchy_image_initramfs_baseline=$nomarchy_image_dir/initramfs-inputs
  nomarchy_image_boot_rebuild=$nomarchy_image_dir/boot-rebuild
  nomarchy_image_unit=nomarchy-provision-hardware.service
  nomarchy_image_systemd_dir=$nomarchy_image_root/etc/systemd/system
}

# Owned by whoever runs this (root on a live system), not a symlink, and not
# writable by anyone else.
nomarchy_image_trusted() {
  local path=$1 owner mode

  [[ -e $path && ! -L $path ]] || return 1
  read -r owner mode < <(stat -c '%u %a' -- "$path") || return 1
  (( owner == EUID && (8#$mode & 8#022) == 0 ))
}

nomarchy_image_manifest_present() {
  [[ -e $nomarchy_image_manifest || -L $nomarchy_image_manifest ]]
}

# Sets nomarchy_image_platform, or fails without guessing whether this is a build.
nomarchy_image_read_manifest() {
  local line key value format="" platform=""

  if [[ ! -d $nomarchy_image_dir || ! -f $nomarchy_image_manifest ]] || ! nomarchy_image_trusted "$nomarchy_image_dir" ||
    ! nomarchy_image_trusted "$nomarchy_image_manifest"; then
    echo "Error: $nomarchy_image_manifest is not a root-owned regular file" >&2
    return 1
  fi

  while IFS= read -r line || [[ -n $line ]]; do
    [[ -n $line && $line != \#* ]] || continue
    if [[ $line != *=* ]]; then
      echo "Error: $nomarchy_image_manifest is malformed: $line" >&2
      return 1
    fi
    key=${line%%=*}
    value=${line#*=}
    case $key in
      format) format=$value ;;
      platform) platform=$value ;;
    esac
  done <"$nomarchy_image_manifest"

  if [[ $format != "1" ]]; then
    echo "Error: $nomarchy_image_manifest is not format=1" >&2
    return 1
  fi
  # Builders written before the platform names settled say generic.
  if [[ $platform == "generic" ]]; then
    platform=x86
  fi
  if [[ $platform != "x86" ]]; then
    echo "Error: $nomarchy_image_manifest names no known platform: ${platform:-none}" >&2
    return 1
  fi

  nomarchy_image_platform=$platform
}

# Holds the image state still for the rest of the caller, so hardware setup and
# a first-boot run never overlap or decide from a manifest the other retires.
# A machine that was never an image has no state and nothing to lock.
nomarchy_image_lock() {
  [[ -e $nomarchy_image_dir || -L $nomarchy_image_dir ]] || return 0
  if [[ ! -d $nomarchy_image_dir ]] || ! nomarchy_image_trusted "$nomarchy_image_dir"; then
    echo "Error: $nomarchy_image_dir is not a root-owned directory" >&2
    return 1
  fi
  exec {nomarchy_image_lock_fd}>>"$nomarchy_image_dir/lock" || return 1
  flock "$nomarchy_image_lock_fd"
}

nomarchy_image_write_queue() {
  local tmp

  tmp=$(mktemp "$nomarchy_image_dir/.deferred-steps.XXXXXX") || return 1
  if (( $# )); then
    printf '%s\n' "$@" >"$tmp" || { rm -f "$tmp"; return 1; }
  fi
  chmod 0644 "$tmp" && mv -f "$tmp" "$nomarchy_image_queue"
}

# Queue every leaf install/hardware/all.sh would run, in its order, running
# none of them, then arm the first-boot service. Rerunning rewrites the same queue.
nomarchy_image_defer_hardware() {
  local listing
  local -a steps=()

  listing=$(
    run_logged() {
      [[ $1 == "$NOMARCHY_INSTALL"/hardware/*.sh && $1 != *..* ]] || {
        echo "Error: cannot defer a step outside the hardware setup: $1" >&2
        exit 1
      }
      printf 'install/%s\n' "${1#"$NOMARCHY_INSTALL"/}"
    }
    source "$NOMARCHY_INSTALL/hardware/all.sh"
  ) || return 1

  [[ -z $listing ]] || mapfile -t steps <<<"$listing"
  nomarchy_image_write_queue "${steps[@]}" || return 1

  install -d -m 0755 "$nomarchy_image_systemd_dir/multi-user.target.wants" &&
    install -m 0644 "$NOMARCHY_INSTALL/provisioning/$nomarchy_image_unit" "$nomarchy_image_systemd_dir/$nomarchy_image_unit" &&
    ln -sfn "/etc/systemd/system/$nomarchy_image_unit" "$nomarchy_image_systemd_dir/multi-user.target.wants/$nomarchy_image_unit" ||
    return 1

  echo "Image build for $nomarchy_image_platform: deferred ${#steps[@]} hardware steps to first boot"
}
