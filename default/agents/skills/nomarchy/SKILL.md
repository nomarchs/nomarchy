---
name: nomarchy
description: >
  REQUIRED for end-user customization of Linux desktop, window manager, or system config.
  Use when editing ANY file in ~/.config/, ~/.config/hypr/, ~/.config/nomarchy/,
  ~/.config/alacritty/, ~/.config/foot/, ~/.config/kitty/, or ~/.config/ghostty/.
  Triggers: Hyprland, window rules, window behavior, animations, keybindings, monitors, gaps, borders,
  blur, opacity, nomarchy-shell, bar, widgets, terminal config, themes, fonts, background,
  night light, idle, lock screen, screenshots, screen recording, reminders, layer rules, workspace
  settings, display config, appearance changes, and user-facing nomarchy commands. Excludes Nomarchy
  source development through `nomarchy dev link` workflows.
---

# Nomarchy Skill

Manage [Nomarchy](https://github.com/nomarchs/nomarchy) Linux systems - a beautiful, fun, agentic Arch Linux distribution with Hyprland.

This skill is for end-user customization on installed systems.
It is not for contributing to Nomarchy source code.

## Topic Guides

Deeper instructions for common areas live next to this file. Read the
matching guide before starting:

- [`hyprland.md`](hyprland.md) - keybindings, monitors, window rules, and other Hyprland config
- [`plugins.md`](plugins.md) - the Nomarchy shell: bar layout, widgets, plugins, idle behavior
- [`theming.md`](theming.md) - themes, backgrounds, and fonts
- [`hooks.md`](hooks.md) - automation hooks that run on system events
- [`capture.md`](capture.md) - screenshots, screen recordings, OCR text capture, and file sharing
- [`contributing.md`](contributing.md) - reporting Nomarchy bugs and submitting fixes upstream

## Critical Safety Rules

For privileged commands, follow the Privilege Escalation rules below: `sudo` when a terminal is available for the password prompt, `pkexec` when it is not. Do not wrap commands that already manage privilege elevation themselves.

**For end-user customization tasks, NEVER modify anything in `/usr/share/nomarchy/`** - but READING is safe and encouraged.

This directory is owned by the nomarchy package. Any local changes will be
overwritten on the next `nomarchy update`.

```
/usr/share/nomarchy/     # READ-ONLY - NEVER EDIT (reading is OK)
├── bin/                    # Command source (packaged binaries are on PATH)
├── config/                 # Default config templates
├── themes/                 # Stock themes
├── default/                # System defaults
├── shell/                  # Nomarchy shell source and defaults
├── migrations/             # Update migrations
└── install/                # Installation scripts
```

**Reading `/usr/share/nomarchy/` is SAFE and useful** - do it freely to:
- Understand how nomarchy commands work: `nomarchy theme set --help` or `cat $(which nomarchy-theme-set)`
- See default configs before customizing: `cat "$NOMARCHY_PATH/config/nomarchy/shell.json"`
- Check stock theme files to copy for customization
- Reference default hyprland settings: `cat /usr/share/nomarchy/default/hypr/*`

**Always use these safe locations instead:**
- `~/.config/` - User configuration (safe to edit)
- `~/.config/nomarchy/themes/<custom-name>/` - Custom themes
- `~/.config/nomarchy/hooks/` - Custom automation hooks

If the request is to develop Nomarchy itself, this skill is out of scope. Follow repository development instructions instead of this skill.

## Privilege Escalation

For an interactive script or command run in a visible terminal, use `sudo` for
privileged work. Nomarchy may grant passwordless `sudo` access to particular
commands, and the terminal is the appropriate place to request a password
when one is needed.

Use `pkexec` only when the caller cannot interact with a terminal or cannot
enter a password there, such as a command launched by an agent or a graphical
background process. Do not replace `sudo` with `pkexec` merely because a
command changes system state.

## System Architecture

Nomarchy is built on:

| Component | Purpose | Config Location |
|-----------|---------|-----------------|
| **Arch Linux** | Base OS | `/etc/`, `~/.config/` |
| **Hyprland** | Wayland compositor/WM | `~/.config/hypr/` |
| **Nomarchy shell** | Status bar + notifications (Quickshell) | `~/.config/nomarchy/shell.json` |
| **Launcher/menus** | Quickshell menu | `~/.config/nomarchy/extensions/nomarchy-menu.jsonc` |
| **Alacritty/Foot/Kitty/Ghostty** | Terminals | `~/.config/<terminal>/` |
| **Nomarchy OSD** | On-screen display | Quickshell plugin |

## Command Discovery

Nomarchy ships a single `nomarchy` CLI that dispatches to all `nomarchy-*` binaries via `nomarchy <group> <action>`. Always prefer this form — it is self-documenting and stable. The underlying `nomarchy-*` binaries still exist on `PATH` and remain safe to read for source.

```bash
# List every documented command and its summary (--all includes hidden commands)
nomarchy commands

# Show the commands inside a group
nomarchy theme --help
nomarchy refresh --help
nomarchy restart --help

# Show help for a specific command (does not execute it)
nomarchy theme set --help

# Machine-readable listing (binary, route, summary, args, aliases)
nomarchy commands --json

# Read a command's source to understand it
cat $(which nomarchy-theme-set)
```

### Command Groups

Run `nomarchy --help` for the full list. The most common groups:

| Group | Purpose | Example |
|-------|---------|---------|
| `nomarchy refresh` | Reset config to defaults (backs up first) | `nomarchy refresh shell` |
| `nomarchy restart` | Restart a service/app | `nomarchy restart shell` |
| `nomarchy toggle` | Toggle feature on/off | `nomarchy toggle nightlight` |
| `nomarchy theme` | Theme management | `nomarchy theme set <name>` |
| `nomarchy bar` | Bar layout and widgets | `nomarchy bar move nomarchy.clock --section right` |
| `nomarchy plugin` | Manage/clone shell plugins | `nomarchy plugin clone nomarchy.clock` |
| `nomarchy hook` | Install automation hooks | `nomarchy hook install theme-set <script>` |
| `nomarchy install` | Install optional software / packages | `nomarchy install docker dbs` |
| `nomarchy launch` | Launch apps | `nomarchy launch browser` |
| `nomarchy capture` | Screenshots and recordings | `nomarchy capture screenshot` |
| `nomarchy reminder` | Desktop notification reminders | `nomarchy reminder 15 "Pickup Jack"` |
| `nomarchy pkg` | Package management | `nomarchy pkg add <pkg>` |
| `nomarchy setup` | Interactive setup wizards | `nomarchy setup security fingerprint` |
| `nomarchy update` | System updates | `nomarchy update` |

## Configuration Locations

Hyprland config lives in `~/.config/hypr/` — see [`hyprland.md`](hyprland.md).
The Nomarchy shell (bar, notifications, plugins, idle) is configured in
`~/.config/nomarchy/shell.json` — see [`plugins.md`](plugins.md).

### Terminals

```
~/.config/alacritty/alacritty.toml
~/.config/foot/foot.ini
~/.config/kitty/kitty.conf
~/.config/ghostty/config
```

**Command:** `nomarchy restart terminal`

### Other Configs

| App | Location |
|-----|----------|
| btop | `~/.config/btop/btop.conf` |
| fastfetch | `/etc/fastfetch/config.jsonc` default; `~/.config/fastfetch/config.jsonc` user override |
| lazygit | `~/.config/lazygit/config.yml` |
| starship | `~/.config/starship.toml` |
| git | `~/.config/git/config` |

## Safe Customization Patterns

### Edit User Config Directly

For simple changes, edit files in `~/.config/`:

```bash
# 1. Read current config
cat ~/.config/hypr/bindings.lua

# 2. Backup before changes
cp ~/.config/hypr/bindings.lua ~/.config/hypr/bindings.lua.bak.$(date +%s)

# 3. Make changes with Edit tool

# 4. Apply changes
# - Hyprland: auto-reloads on save, but MUST validate with `hyprctl reload` and `hyprctl configerrors`
# - Nomarchy shell: shell.json and user plugin code under ~/.config/nomarchy/plugins/ hot-reload on save
# - Menus/launcher: ~/.config/nomarchy/extensions/nomarchy-menu.jsonc hot-reloads on save
# - Terminals: apply with `nomarchy restart terminal` (reloads running terminals; foot picks changes up in new windows)
```

### Reset to Defaults -- ALWAYS SEEK USER CONFIRMATION BEFORE RUNNING

When customizations go wrong:

```bash
# Reset specific config (creates backup automatically)
nomarchy refresh shell
nomarchy refresh hyprland

# The refresh command:
# 1. Backs up current config with timestamp
# 2. Copies default from $NOMARCHY_PATH/config/
# 3. Restarts the component where the refresh needs it (e.g. `refresh shell`)
```

## System Commands

```bash
nomarchy update                  # Full system update
nomarchy version                 # Show Nomarchy version
nomarchy debug --no-sudo --print # Debug info (ALWAYS use these flags)
nomarchy system lock             # Lock screen
nomarchy system shutdown         # Shutdown
nomarchy system reboot           # Reboot
```

**IMPORTANT:** Always run `nomarchy debug` with `--no-sudo --print` flags to avoid interactive sudo prompts that will hang the terminal.

## Troubleshooting

```bash
# Get debug information (ALWAYS use these flags to avoid interactive prompts)
nomarchy debug --no-sudo --print

# Reset specific config to defaults
nomarchy refresh <app>

# Refresh specific config file
# config-file path is relative to ~/.config/
# eg. `nomarchy refresh config hypr/hyprland.lua` will refresh ~/.config/hypr/hyprland.lua
nomarchy refresh config <config-file>

# Full reinstall of configs (nuclear option)
nomarchy reinstall
```

## Decision Framework

When user requests system changes:

1. **Is it a stock nomarchy command?** Use it directly
2. **Is it a config edit?** Edit in `~/.config/`, never `/usr/share/nomarchy/`
3. **Is it a theme customization?** Follow [`theming.md`](theming.md); create a NEW custom theme directory
4. **Is it automation?** Follow [`hooks.md`](hooks.md); use `nomarchy hook install` and the hook `.d` directories
5. **Is it a package install?** Use `nomarchy pkg add <pkgs...>` (or `nomarchy pkg aur add <pkgs...>` for AUR-only packages)
6. **Is it built-in shell/plugin code?** Follow [`plugins.md`](plugins.md); clone it with `nomarchy plugin clone`, never edit the packaged copy
7. **Unsure if command exists?** Run `nomarchy commands` (or `nomarchy <group> --help` for one group)

### Reminder Requests

When the user asks to set a reminder, use `nomarchy reminder <minutes> [message]` directly. Convert natural language durations to minutes and title-case short reminder labels when appropriate.

```bash
nomarchy reminder 15 "Pickup Jack"
nomarchy reminder 60 "Check laundry"
nomarchy reminder show
nomarchy reminder clear
```

## Out of Scope

This skill intentionally does not cover Nomarchy source development. Do not use this skill for:
- Editing files in `/usr/share/nomarchy/` (`bin/`, `config/`, `default/`, `shell/`, `themes/`, `migrations/`, etc.)
- Creating or editing migrations
- Running `nomarchy dev ...` commands

## Example Requests

- "Change my theme to catppuccin" -> `nomarchy theme set catppuccin`
- "Add a keybinding for Super+E to open file manager" -> Check existing bindings first, then use `o.rebind` to replace one or `o.bind` to add one in `~/.config/hypr/bindings.lua`
- "Configure my external monitor" -> Edit `~/.config/hypr/monitors.lua`
- "Make the window gaps smaller" -> Edit `~/.config/hypr/looknfeel.lua`
- "Turn on night light" -> `nomarchy toggle nightlight` (for time-based schedules, edit `~/.config/hypr/hyprsunset.conf` profiles, then `nomarchy restart hyprsunset`)
- "Set a reminder to pickup jack in 15 minutes" -> `nomarchy reminder 15 "Pickup Jack"`
- "Show my reminders" -> `nomarchy reminder show`
- "Clear all reminders" -> `nomarchy reminder clear`
- "Customize the catppuccin theme colors" -> Overlay: put an edited `colors.toml` in `~/.config/nomarchy/themes/catppuccin/`, then re-apply the theme (see `theming.md`)
- "Run a script every time I change themes" -> Install it with `nomarchy hook install theme-set <script>`
- "Change how workspace labels are rendered" -> Clone `nomarchy.workspaces`, which switches the bar to `<username>.workspaces`, then edit the clone
- "Lock after ten minutes" -> Set `idle.lock` to `600` in `~/.config/nomarchy/shell.json`
- "Reset shell/bar to defaults" -> `nomarchy refresh shell`
- "Record my screen" -> `nomarchy screenrecord --fullscreen`, then `nomarchy screenrecord --stop-recording` (see `capture.md`)
- "Report this bug to Nomarchy" -> Gather diagnostics and a capture of the problem, then file it (see `contributing.md`)
