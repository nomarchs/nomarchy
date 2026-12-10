# Pacman repository templates: a pacman.conf and mirrorlist for each channel,
# copied into place whole, from default/pacman.
# Sourcing this file only defines functions; it never changes the system.

# The directory holding <platform>'s pacman-<channel>.conf and
# mirrorlist-<channel>. A channel without both files isn't offered there.
omarchy_pacman_templates() {
  case ${1:-} in
    x86) echo "$OMARCHY_PATH/default/pacman" ;;
    *)
      echo "Error: Unknown platform '${1:-}'." >&2
      return 1
      ;;
  esac
}

# The channel a machine takes when none is named. x86 offers stable alone:
# Nomarchy publishes one repository, [nomarchy], over Arch's rolling mirrors.
omarchy_pacman_default_channel() {
  case ${1:-} in
    x86) echo stable ;;
    *)
      echo "Error: Unknown platform '${1:-}'." >&2
      return 1
      ;;
  esac
}

# The channel whose repositories a linked dev checkout uses, and the packages
# it keeps installed: x86 has a single channel.
omarchy_pacman_dev_channel() {
  case ${1:-} in
    x86) echo stable ;;
    *)
      echo "Error: Unknown platform '${1:-}'." >&2
      return 1
      ;;
  esac
}
