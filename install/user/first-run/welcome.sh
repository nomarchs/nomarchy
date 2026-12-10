# The catalog entry holds a real newline, not a literal \n: the card renders the
# body as it arrives, and elides past three lines.
nomarchy-notification-send -u critical -g  "$(nomarchy-i18n firstRun.keybindingsTitle)" \
  "$(nomarchy-i18n firstRun.keybindingsBody)" \
  --exec nomarchy-menu-keybindings
