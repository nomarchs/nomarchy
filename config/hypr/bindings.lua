-- Keep only your personal keybinding overrides here. Add new bindings with
-- o.bind or replace defaults with o.rebind.

-- See current bindings and descriptions:
--   nomarchy menu keybindings --print

-- To disable every Nomarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.nomarchy"), then add
-- only the bindings you want below:
--   nomarchy_default_bindings = false

-- To disable all preinstalled app/webapp bindings, set:
--   nomarchy_preinstalled_bindings = false

-- Add a new binding.
-- o.bind("SUPER + SHIFT + R", "SSH", "alacritty -e ssh your-server")

-- Change an existing binding. o.rebind takes the same arguments as o.bind.
-- This example replaces the default file manager with Flea.
-- o.rebind("SUPER + SHIFT + F", "File manager", { launch = "flea" })

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, { panel = "nomarchy.emojis" })
