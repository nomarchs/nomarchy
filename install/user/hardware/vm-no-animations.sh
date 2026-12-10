# A VM usually renders on the CPU, where animations and transparency cost
# every frame, so start it without them and with opaque windows.
# nomarchy-toggle-animations and Appearance > Windows > Window Opacity bring them
# back. This runs before any Hyprland session exists, so place the flags
# directly rather than through the commands, which reload Hyprland.
if nomarchy-hw-vm; then
  echo "Detected a virtual machine. Turning off animations and transparency."
  mkdir -p "$HOME/.local/state/nomarchy/toggles/hypr"
  cp "$NOMARCHY_PATH/default/hypr/toggles/no-animations.lua" "$HOME/.local/state/nomarchy/toggles/hypr/"
  cp "$NOMARCHY_PATH/default/hypr/toggles/window-opaque.lua" "$HOME/.local/state/nomarchy/toggles/hypr/"
fi
