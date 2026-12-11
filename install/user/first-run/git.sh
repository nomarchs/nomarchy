# An upgrade, or a run of nomarchy-setup-git, can have set the identity already.
if [[ -z $(git config --global user.name) || -z $(git config --global user.email) ]]; then
  nomarchy-notification-send -u critical -g  "$(nomarchy-i18n firstRun.gitTitle)" "$(nomarchy-i18n firstRun.gitBody)" \
    --exec nomarchy-launch-floating-terminal-with-presentation nomarchy-setup-git
fi
