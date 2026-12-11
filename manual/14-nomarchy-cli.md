# Nomarchy CLI

Nomarchy is usually controlled through the hotkeys and the Nomarchy menu (`Super + Space`). But you can also control it through the `nomarchy` CLI. This is particularly helpful when you're having an AI agent work with you on customization or configuration.

The CLI has access to all the internal tooling that is used both via the menu and otherwise. You can see everything that's available by running `nomarchy` in the terminal.

It looks something like this:

```
~ ❯ nomarchy
Nomarchy command center

Usage:
  nomarchy <command> [args...]
  nomarchy commands [--all] [--json] [--check]
  nomarchy <group> --help
  nomarchy <group> <command> --help

Common commands:
  nomarchy update              Update Nomarchy and system packages
  nomarchy theme list          List available themes
  nomarchy theme set <name>    Apply a theme
  nomarchy font list           List available fonts
  nomarchy screenshot          Take a screenshot
  nomarchy debug               Print debugging information

Groups:
  agent          AI coding agents, their usage, and subscription accounts
  audio          Audio input and output controls
  bar            Nomarchy shell bar layout and settings
  battery        Battery status helpers
  bluetooth      Bluetooth device controls
  branch         Nomarchy git branch management
  branding       About and screensaver branding
  brightness     Display and keyboard brightness
  capture        Screenshots and screen recording
  channel        Nomarchy release channel management
  clipboard      Clipboard helpers
  cmd            Command and shortcut helpers
  config         System configuration helpers
  debug          Diagnostics and support logs
  ...
```

And you can dive deeper on every group:

```
~ ❯ nomarchy capture
Capture commands — Screenshots and screen recording:
  nomarchy capture qr                                                                                                                                                                                                       Decode a QR code from a screenshot region
  nomarchy capture screenrecording [--fullscreen] [--with-desktop-audio] [--with-microphone-audio] [--with-webcam] [--webcam-device=<device>] [--webcam-size=<small|medium|large>] [--resolution=<size>] [--stop-recording]  Start or stop screen recording
  nomarchy capture screenrecording with webcam                                                                                                                                                                              Pick a webcam and start a screen recording with it
  nomarchy capture screenshot [smart|region|windows|fullscreen|scroll] [copy|save]                                                                                                                                          Take a screenshot
  nomarchy capture text                                                                                                                                                                                                     Extract text from a screenshot region with OCR
  nomarchy capture webcam resize <smaller|larger|reset|small|medium|large>                                                                                                                                                  Resize the active webcam recording overlay
```

Every command takes `--help` too, whether you ask a whole group (`nomarchy capture --help`) or a single command (`nomarchy capture screenshot --help`).

### Opening the menu from the terminal

The Nomarchy menu is scriptable as well, which is handy for your own keybindings. `nomarchy menu` opens it at the root, and you can jump straight to any point in the tree by naming it: `nomarchy menu summon appearance.theme` goes right to the theme picker, `nomarchy menu toggle system` opens the system menu and closes it again if it's already up, and `nomarchy menu close` puts it away.
