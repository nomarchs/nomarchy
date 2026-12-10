# Themes, Backgrounds, and Fonts

Read this before changing themes, backgrounds, fonts, or theme colors.

## Theme Commands

```bash
nomarchy theme list              # Show available themes
nomarchy theme current           # Show current theme
nomarchy theme set <name>        # Apply theme ("Tokyo Night" and "tokyo-night" both work)
nomarchy theme bg next           # Cycle background
nomarchy theme install <url>     # Install from git repo
```

## Making a New Theme

1. Create a directory under `~/.config/nomarchy/themes`.
2. See how an existing theme is done via `/usr/share/nomarchy/themes/catppuccin`.
3. Download a matching background (or several) from the internet and put them in `~/.config/nomarchy/themes/<name-of-new-theme>/backgrounds/`.
4. When done with the theme, run `nomarchy theme set "Name of new theme"`.

Additional user backgrounds for any theme (stock or custom) go in
`~/.config/nomarchy/backgrounds/<theme-slug>/`.

## What a Theme Installed From a Repo May Not Contain

A theme the user wrote by hand in `~/.config/nomarchy/themes` is unrestricted, as
are Nomarchy's own themes. From a theme cloned by `nomarchy theme install`, Nomarchy
drops only what runs code: any `*.lua` (Hyprland requires a theme's
`hyprland.lua` and `gum_env.lua` at login, Neovim loads `neovim.lua` at startup),
the terminal configs `alacritty.toml`, `foot.ini`, `ghostty.conf` and
`kitty.conf` (each names the program the terminal launches), and `vscode.json`
(names a VS Code extension to install). Those are regenerated from `colors.toml`
through `$NOMARCHY_PATH/default/themed/*.tpl`, and named on stderr.

Everything else a cloned theme ships is kept, including `btop.theme`,
`chromium.theme`, `helix.toml`, `icons.theme`, `keyboard.rgb` and `shell.toml`.
Nomarchy tells a cloned theme from the user's own by the `.git` directory a clone
leaves behind.

To change how Nomarchy themes an app for every theme, write the template rather
than the theme: `~/.config/nomarchy/themed/<config-name>.tpl` overrides the
built-in one. See `docs/theming.md` in the Nomarchy repo.

## Customizing a Stock Theme

Never edit stock themes under `/usr/share/nomarchy/themes/` — changes are lost
on update. Two safe options:

Both write into `~/.config/nomarchy/themes`, where a theme the user wrote is
unrestricted — the list above applies only to a theme cloned from a repo.

**Overlay (preferred for small tweaks):** create a user theme directory with
the SAME slug containing only the files you want to change. When the theme is
applied, the stock theme is copied first and your files win on top:

```bash
mkdir -p ~/.config/nomarchy/themes/catppuccin
cp /usr/share/nomarchy/themes/catppuccin/colors.toml ~/.config/nomarchy/themes/catppuccin/
# Edit the copied colors.toml, then re-apply:
nomarchy theme set catppuccin
```

**Fork:** copy the whole stock theme under a new name for a fully independent
variant:

```bash
cp -r /usr/share/nomarchy/themes/catppuccin ~/.config/nomarchy/themes/catppuccin-custom
# Edit ~/.config/nomarchy/themes/catppuccin-custom/, then:
nomarchy theme set catppuccin-custom
```

## Fonts

```bash
nomarchy font list               # Available fonts
nomarchy font current            # Current font
nomarchy font set <name>         # Change font
```
