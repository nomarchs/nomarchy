-- Frosted glass from the glassy Starship (#14726): whatever is behind a
-- see-through window or shell surface is blurred. Terminals get the see-through
-- background itself from nomarchy-theme-set-glass, which keeps their text crisp.
require("default.hypr.glass")()

-- GTK apps fade as a whole, since GTK draws their backgrounds solid, and get
-- their blur from the backdrop-filter Glassy adds to the user's gtk.css.
o.window("org\\.gnome\\.Nautilus", { opacity = "0.75 0.75" })

hl.layer_rule({
  match = { namespace = "^(nomarchy-bar|nomarchy-menu|nomarchy-notifications|nomarchy-osd|nomarchy-polkit|nomarchy-reminders|nomarchy-clipboard|nomarchy-emojis|nomarchy-image-selector|nomarchy-keyboard-panel|nomarchy-network-qr)$" },
  blur = true,
  ignore_alpha = 0.3,
})
