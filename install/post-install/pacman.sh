# Configure pacman after package installation completes. Offline target package
# installs use the live ISO's offline pacman.conf until this final restore,
# which copies the templates in default/pacman plus this machine's regional
# additions (nomarchy-apply-pacman).
"$NOMARCHY_PATH/bin/nomarchy-apply-pacman"

# Wait for CUPS to own the file, the way nomarchy-settings does, so pacman does
# not turn the override into a .pacnew during ISO package installation.
if [[ -f $NOMARCHY_PATH/etc-overrides/cups-cups-files.conf && -f /etc/cups/cups-files.conf ]]; then
  install -m 0640 -o root -g cups "$NOMARCHY_PATH/etc-overrides/cups-cups-files.conf" /etc/cups/cups-files.conf
  rm -f /etc/cups/cups-files.conf.pacnew
fi
