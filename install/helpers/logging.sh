nomarchy_log_to_stdout() {
  [[ ${NOMARCHY_LOG_TO_STDOUT:-} == "1" || -z ${NOMARCHY_INSTALL_LOG_FILE:-} ]]
}

nomarchy_log_line() {
  if nomarchy_log_to_stdout; then
    echo "$1"
  else
    echo "$1" >>"$NOMARCHY_INSTALL_LOG_FILE"
  fi
}

start_install_log() {
  if ! nomarchy_log_to_stdout; then
    mkdir -p "$(dirname "$NOMARCHY_INSTALL_LOG_FILE")"
    touch "$NOMARCHY_INSTALL_LOG_FILE"
    chmod 666 "$NOMARCHY_INSTALL_LOG_FILE" 2>/dev/null || true
  fi

  export NOMARCHY_START_TIME="${NOMARCHY_START_TIME:-$(date '+%Y-%m-%d %H:%M:%S')}"
  export NOMARCHY_START_EPOCH="${NOMARCHY_START_EPOCH:-$(date +%s)}"

  nomarchy_log_line "=== Nomarchy Setup Started: $NOMARCHY_START_TIME ==="
}

stop_install_log() {
  local end_time end_epoch duration mins secs
  end_time=$(date '+%Y-%m-%d %H:%M:%S')
  end_epoch=$(date +%s)

  nomarchy_log_line "=== Nomarchy Setup Completed: $end_time ==="

  if [[ -n ${NOMARCHY_START_EPOCH:-} ]]; then
    duration=$((end_epoch - NOMARCHY_START_EPOCH))
    mins=$((duration / 60))
    secs=$((duration % 60))
    nomarchy_log_line "Nomarchy setup: ${mins}m ${secs}s"
  fi
}

run_logged() {
  local script="$1"
  local exit_code errexit_was_set=0

  nomarchy_log_line "[$(date '+%Y-%m-%d %H:%M:%S')] Starting: $script"

  case $- in
    *e*)
      errexit_was_set=1
      set +e
      ;;
  esac

  local runner=(bash -eE)
  if [[ ${NOMARCHY_INSTALL_DEBUG:-} == "1" ]]; then
    runner=(bash -x -eE)
  fi

  if nomarchy_log_to_stdout; then
    PS4='+ ${BASH_SOURCE[0]##*/}:${LINENO}:${FUNCNAME[0]:-main}: ' \
      "${runner[@]}" -c 'source "$1"' bash "$script" </dev/null 2>&1
  else
    PS4='+ ${BASH_SOURCE[0]##*/}:${LINENO}:${FUNCNAME[0]:-main}: ' \
      "${runner[@]}" -c 'source "$1"' bash "$script" </dev/null >>"$NOMARCHY_INSTALL_LOG_FILE" 2>&1
  fi

  exit_code=$?
  (( errexit_was_set )) && set -e

  if (( exit_code == 0 )); then
    nomarchy_log_line "[$(date '+%Y-%m-%d %H:%M:%S')] Completed: $script"
  else
    nomarchy_log_line "[$(date '+%Y-%m-%d %H:%M:%S')] Failed: $script (exit code: $exit_code)"
  fi

  return $exit_code
}
