# Setup user theme folder and seed the default only when no theme exists yet.
mkdir -p ~/.config/nomarchy/themes

if [[ ! -s $HOME/.local/state/nomarchy/current/theme.name ]]; then
  # iso-chroot and provision-owner both run without a live session to notify.
  if [[ ${NOMARCHY_SETUP_CONTEXT:-runtime} != "runtime" ]]; then
    NOMARCHY_THEME_HEADLESS=1 nomarchy-theme-set "Tokyo Night"
    rm -f ~/.config/chromium/SingletonLock # otherwise archiso owns the Chromium singleton
  else
    nomarchy-theme-set "Tokyo Night"
  fi
fi
nomarchy-theme-set-pi --activate
nomarchy-theme-set-fcitx5 --activate

mkdir -p ~/.config/btop/themes
ln -snf "$HOME/.local/state/nomarchy/current/theme/btop.theme" ~/.config/btop/themes/current.theme
