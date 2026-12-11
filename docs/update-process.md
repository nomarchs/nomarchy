# Nomarchy update process

This document describes the intended update behavior now that Nomarchy is
package-backed. It covers the blessed update path plus what happens when a user attempts to
bypass it:

1. `nomarchy update` — the blessed interactive Nomarchy update flow.
2. `sudo pacman -Syu` — guarded by Nomarchy and aborted with instructions unless
   the user explicitly bypasses the guard.

The design goal is:

- `nomarchy update` owns the visible update pipeline: package transaction,
  migrations, post-update hooks, update-state refresh, and restart checks.
- Migrations run per-user after pacman finishes, because they may need `$HOME`,
  DBus/session state, a graphical session, sudo, or user interaction.
- Users who bypass `nomarchy update` are nudged back by the pacman guard; if they
  explicitly bypass it, their session is notified when migrations are pending.

## State and coordination files

| Path | Owner | Purpose |
| --- | --- | --- |
| `${XDG_RUNTIME_DIR:-/tmp}/nomarchy-update.lock` | user | Prevent overlapping update runs. Owned by `nomarchy-update-lock`; compatibility wrappers inherit/respect it. |
| `${XDG_RUNTIME_DIR}/nomarchy-update-stay-awake/` | user | Private mode-0700 inhibitor coordination state. If no runtime directory is available, the helper uses the validated mode-0700 `/tmp/nomarchy-$UID/` fallback. |
| `/tmp/nomarchy-update.log` | user | Transcript of `nomarchy update`, used by `nomarchy-update-analyze-logs`. |
| `~/.local/state/nomarchy/current/` | user | Generated active theme, selected theme name, and current background symlink. |
| `~/.local/state/nomarchy/migrations/` | user | Per-user migration markers. |
| `~/.local/state/nomarchy/reboot-required` | user | Optional reboot marker checked by `nomarchy-update-restart`. |
| `~/.local/state/nomarchy/restart-*-required` | user | Optional service/app restart markers checked by `nomarchy-update-restart`. The shell needs no marker: it is restarted unconditionally after every update. |

## Migration layout

See [`migrations.md`](../agents/skills/migrations.md) for the full migration model, authoring
guidelines, and troubleshooting notes.

Migrations live in:

```text
migrations/*.sh
```

They run as the current user through:

```bash
nomarchy-migrate
```

Completion state is per-user:

```text
~/.local/state/nomarchy/migrations/<migration filename>
```

Every user gets a chance to run every migration. Migrations run as the user;
privileged work should invoke the appropriate helper or privilege prompt.
Migrations must be idempotent; if one user already applied a machine-wide repair,
the migration should no-op for other users.

When invoked by the update, migrations share its single sudo authorization. The standalone migration runner has its own security changes in the migration-boundary PR; this update change does not establish that standalone boundary. Historical migrations remain strictly ordered.

For watchers and diagnostics, `nomarchy-migrate --pending` prints pending
migration names and exits `0` when any are pending. When no migrations are
pending, it prints nothing and exits non-zero.

## Raw pacman guard

The `nomarchy` package installs an ALPM pre-transaction hook alongside its guard
binary:

```text
/usr/share/libalpm/hooks/00-nomarchy-update-guard.hook
/usr/bin/nomarchy-update-pacman-guard
```

It triggers on package upgrades and runs:

```bash
nomarchy-update-pacman-guard
```

The guard detects direct pacman system-upgrade commands like `pacman -Syu` or
`pacman --sync --refresh --sysupgrade`. If the upgrade was not launched by an
Nomarchy update command, the hook exits non-zero with `AbortOnFail`, which stops
the transaction before packages are changed.

`nomarchy-update-system-pkgs`, `nomarchy-refresh-pacman`, `nomarchy-reinstall-pkgs`,
and `nomarchy-channel-set` run pacman through the hidden `nomarchy-update-pacman`
helper (the v4 upgrader sets `NOMARCHY_UPDATE_PACMAN=1` directly):

```bash
sudo env NOMARCHY_UPDATE_PACMAN=1 systemd-run --scope --quiet --collect pacman ...
```

so the guard allows Nomarchy-owned update flows. The `systemd-run --scope`
wrapper registers the transaction as a PID 1 scope: upgrading systemd reexecs
the system and user managers mid-transaction, and a pacman left inside a
user-session scope can be SIGKILLed by that reexec. On unbooted systems (such
as the installer chroot) the helper runs pacman directly. A user can intentionally bypass
the guard with:

```bash
sudo env NOMARCHY_ALLOW_DIRECT_PACMAN=1 pacman -Syu
```

The guard does not start `nomarchy update` itself because pacman is already in a
transaction setup path; it only aborts with instructions.

The `nomarchy` package also installs ALPM hooks for `nomarchy-settings` / `nomarchy-settings-dev` installs and upgrades. The pre-transaction hook runs `nomarchy-hyprland-reload-guard pause` to disable live Hyprland config reloads while `/usr/share/nomarchy/default/hypr/**` is replaced. The post-transaction hook runs `nomarchy-hyprland-reload-guard resume`, forces one `hyprctl reload`, and restores the session's previous `misc.disable_autoreload` and `debug.suppress_errors` values. A session whose Hyprland binary the same transaction replaced is left paused with errors hidden instead: it predates the new config, and both settings go away when it restarts on the new binary.

## Path 1: `nomarchy update`

High-level flow:

```text
nomarchy-update
  ├─ ensure transcript logging through script(1) → /tmp/nomarchy-update.log
  ├─ nomarchy-update-lock
  │    └─ acquire the update lock and run nomarchy-update inside it
  ├─ nomarchy-update-requires-free-space
  │    └─ abort below the configured free-space threshold on /
  ├─ confirm unless -y
  ├─ authorize sudo once, then keep the timestamp fresh in the background
  ├─ nomarchy-update-pkg-prune
  │    └─ trim the pacman cache to two versions per package, deliberately
  │       before the snapshot since the cache lives on the snapshotted subvolume
  ├─ create snapper snapshot (skipped silently without snapper; snapper
  │  installed but unconfigured fails the snapshot loudly, pointing at
  │  install/config/snapper.sh, and the update continues without one)
  ├─ nomarchy-update-stay-awake start
  ├─ run system-package updates
  ├─ restart the shell when migrations are pending, so they reach current code
  ├─ run migrations
  ├─ automatically remove orphan packages and run log analysis
  ├─ clear the shell update indicator: the update just installed what it showed
  ├─ restart marked services and the shell
  ├─ run the post-update hook, then update mise tools (a failed tool update
  │  warns and the update continues)
  ├─ update AUR packages
  ├─ nomarchy-update-boot, then stop the keepalive
  │    └─ the platform's boot package proves the boot files boot the updated system
  ├─ nomarchy-update-stay-awake stop
  │    └─ release the sleep inhibitor and restore shell idle state, if changed
  └─ offer the unprivileged reboot prompt, only when the boot files were verified
```

Important behavior:

- `nomarchy update`, `nomarchy-refresh-pacman` and `nomarchy-channel-set` are ordinary scripts that run with the caller's environment, so hooks and mise see the user's own PATH. They gain no privilege of their own beyond the `sudo` calls they make.
- In dev-link mode, `nomarchy update` fast-forwards the active checkout from its configured upstream before changing system packages or running migrations.
- Sudo behaves as it does everywhere else: one password is good for 10 minutes in the same terminal (`etc/sudoers.d/nomarchy-sudo-timeout`), and no Nomarchy command invalidates it. The update asks once right after confirmation (it runs inside `script`'s own pseudo-terminal, so a password typed in the calling terminal does not carry in), then a background keepalive refreshes the timestamp every minute so long downloads, migrations, hooks, AUR builds, and mise never outlast it. Every step shares that authorization, and the keepalive stops after the boot check. The authorization runs a command rather than `sudo -v`, so passwordless sudo still needs no prompt. Stay-awake reuses a cached authorization non-interactively when it has no terminal, rather than asking through polkit.
- AUR packages build against the upgraded system, so they run after it, under the same authorization as everything else.
- Sleep inhibition authenticates before detaching, drops the held command back to the caller, and closes both update lock descriptors before the persistent process starts. Cleanup accepts only caller-owned, mode-0600, single-link state and revalidates the recorded PID, process start time, owner, and random token immediately before every signal.
- Channel switching makes sure `nomarchy` and `nomarchy-settings` are installed with a direct `pacman -S`, since the refresh before it can already have installed an older release without this tree's helpers, then hands off to the destination's own `nomarchy update`.
- `-y` exports `NOMARCHY_UPDATE_UNATTENDED=1` and suppresses Nomarchy confirmation prompts. Conflict handoff reports and skips instead of blocking. Orphan packages are automatically removed during every update. Privileged commands still require the one sudo authorization.
- The free-space requirement uses a 10 GiB threshold and stops the update before
  confirmation when it is not met. If free space cannot be determined, the
  check is silently skipped. Set `NOMARCHY_UPDATE_FORCE=1` to bypass the check.
- `nomarchy update` checks/runs migrations in the same visible terminal via
  `nomarchy-migrate` after pacman finishes.
- A failure should leave enough output in `/tmp/nomarchy-update.log` and the
  terminal transcript to debug.
- The boot check is the [lifecycle dispatch](lifecycle-dispatch.md) operation `update-verify`, a no-op on platforms whose boot chain needs no handling of its own, x86 included: nothing runs and nothing asks for root. It is the last sudo-capable step, after AUR packages, so it also covers the initramfs rebuilds they trigger. When it fails, the update finishes its remaining steps, then exits non-zero without the reboot prompt: the update is not finished. A machine without its platform's boot package at all predates it: the update warns that its boot files were not verified and finishes. There is no check before the packages change: where `nomarchy-hw-platform` can't tell the platform, the update installs its packages, and the update then fails verification, without the reboot prompt.

## Path 2: direct `sudo pacman -Syu` attempt

High-level flow:

```text
sudo pacman -Syu
  ├─ pre-transaction guard aborts and tells the user to run nomarchy update
  └─ if explicitly bypassed, upgrades nomarchy and related packages
  └─ at that user's next login
       ├─ graphical-session.target starts
       ├─ nomarchy-migrate-notify.service starts after it
       ├─ nomarchy-migrate-notify checks nomarchy-migrate --pending
       ├─ if this user has missing migration state, show notification
       └─ click opens terminal: nomarchy-migrate
```

Login is deliberately the only trigger. A watcher on the packaged migration
directory cannot distinguish a bypassed `pacman -Syu` from the package
transaction inside a normal `nomarchy update`, so it fired notifications for
migrations that `nomarchy-migrate` was about to apply in the visible update
terminal. The retired unit was `nomarchy-update-user-notify.path`.

Retiring that watcher through a migration cannot come in time for the update
that retires it: pacman writes the migration directory, the watcher fires, and
only then does `nomarchy-migrate` reach the migration that stops it. So the
notifier also refuses to run while `nomarchy update` holds its
`$XDG_RUNTIME_DIR/nomarchy-update.lock`, which covers the stale watcher and any
trigger added later — during an update, every pending migration is by
definition already being applied a step away. It checks again after waiting for
the notification server, since that wait is long enough for an update to start
underneath it.

The notifier reads only its own user's runtime directory, never the `/tmp` path
`nomarchy-update` falls back to when `XDG_RUNTIME_DIR` is unset. A shared lock
file belongs to whoever created it first, so honouring it would let one user
silence another user's notification. Missing an update and showing a redundant
toast is the better failure.

Suppression is why `nomarchy-update-stay-awake` starts its sleep inhibitor with
the lock descriptor closed. That inhibitor outlives the step that starts it, so
an update killed before cleanup would otherwise leave it holding the flock
indefinitely — blocking later updates and, now that the notifier reads the same
lock, silencing migration notifications at every login.

Fallbacks:

- `nomarchy-provision-first-run` enables `nomarchy-migrate-notify.service`, which also
  covers users created after install: their per-user migration markers are
  missing, so their first login prompts them to run every shipped migration.
- The package ships `nomarchy-update-user-notify.service` as a symlink onto
  `nomarchy-migrate-notify.service`. Users set up before the rename hold an
  absolute `graphical-session.target.wants` symlink to the old path, and the
  migration that repoints it only runs for users who run an update — the
  opposite of who the notifier is for. That upstream migration (Omarchy's
  `1785095882`) was removed with the other upstream migrations.
- The notifier is ordered after `graphical-session.target`, so an action that
  launches through `uwsm-app` cannot block the target that gates UWSM's app
  daemon.
- The notifier waits for a live notification server before sending, because
  `graphical-session.target` can be reached before the shell claims
  `org.freedesktop.Notifications`.
- The notifier is only a prompt. It does not run migrations in the background.
- A session that is already open when another user updates is not re-checked;
  it picks the migrations up at its next login, or whenever that user runs
  `nomarchy-migrate` or `nomarchy update`.
- Direct pacman updates do not run `nomarchy-hook post-update` unless the user
  explicitly runs that hook; without a package-update marker, the only pending
  state we can derive is missing per-user migration markers.

## Shell update indicator

The bar widget `nomarchy.system-update` runs:

```bash
nomarchy-update-available
```

`nomarchy-update-available` checks the active Nomarchy sources for updates:

- new upstream commits for the active dev-linked checkout
- `nomarchy`, when installed

The dev check fetches the checkout's configured upstream before comparing it
with `HEAD`. A failed fetch is quiet and falls back to the existing remote-
tracking state.

Exit codes:

- `0` — Nomarchy updates are available; stdout is the update list.
- non-zero — no Nomarchy updates are available; stdout says Nomarchy is up to date.

The widget runs this check on shell startup and every six hours. Clicking the
update icon launches `nomarchy-update` in a floating terminal.

## Channels and versions

There are two channels, and both use the same repositories: Nomarchy's `[nomarchy]` repository (`pkgs1.nomarchy.dev`, then `pkgs2.nomarchy.dev`) after Arch's `core`, `extra` and `multilib` from Arch's own rolling mirrors, so an Arch package always wins over one of the same name in `[nomarchy]`. `[nomarchy]` carries `nomarchy` and `nomarchy-settings`; there are no `-dev` builds.

- `stable` runs the packaged runtime in `/usr/share/nomarchy`.
- `dev` links the runtime to a git checkout of `github.com/nomarchs/nomarchy` in `~/nomarchy` via the dev-link mechanism, after which `nomarchy update` fast-forwards that checkout as well as upgrading packages. `nomarchy` and `nomarchy-settings` stay installed.

`nomarchy-channel-set <stable|dev>` switches. Both directions refresh pacman (`nomarchy-refresh-pacman`), install `nomarchy` and `nomarchy-settings` if missing through a guard-allowed pacman run, and hand off to `nomarchy update`. Switching to `dev` asks first, clones the checkout if it is missing, and refuses before linking or touching pacman when the path is occupied by something else, the checkout lacks `bin/nomarchy-update` or `bin/nomarchy-refresh-pacman`, or the machine has a region (see [regions](regions.md)) the checkout can't render. The refresh then runs from the checkout, with its templates. Switching to `stable` unlinks a checkout. Channel switching runs the `pre-refresh-pacman` hook once, during its refresh step, after the package config is re-synced and before the refresh transaction. It does not run if the switch fails earlier.

The repositories are a pacman.conf and mirrorlist, `default/pacman/pacman.conf` and `default/pacman/mirrorlist`, which `nomarchy-apply-pacman` (with this machine's regional mirrors ahead of the mirrorlist) copies into place whole at install finalization, `nomarchy-refresh-pacman`, a channel change and `nomarchy-reinstall-pkgs`; a refresh backs up the old pair first. `nomarchy-refresh-pacman` takes no channel; it still accepts a leftover `stable` argument, which older callers pass, and refuses any other argument before anything changes.

There is no version file at runtime. `nomarchy-version` derives the version from `pacman -Q nomarchy`, or reports `dev (<hash>)` for a linked checkout. `nomarchy-channel-current` prints `dev` for a linked checkout (an unset `NOMARCHY_PATH`, as over plain SSH, counts as the package path), `stable` when `nomarchy` is installed, and `unknown` otherwise; `nomarchy-version-channel`, which fastfetch calls, prints the same.

## Update-related binaries

This inventory is intentionally opinionated. Some commands are useful as stable
leaf commands; others exist mostly because the old update flow accreted small
scripts.

| Binary | Current purpose | Keep? / Question |
| --- | --- | --- |
| `nomarchy-update` | Public user command. Adds transcript logging, confirmation, snapshot, and restart checks around the locked, sleep-inhibited update pipeline. | **Keep.** This is the blessed entry point and orchestrates the update pipeline. |
| `nomarchy-update-lock` | Hidden command wrapper that holds the per-user update lock while its child runs. | **Keep internal/hidden.** Isolates update concurrency and lock descriptor handling. |
| `nomarchy-update-stay-awake` | Hidden helper that starts or stops update-owned sleep and idle inhibition, restoring only the state it changed. | **Keep internal/hidden.** Keeps inhibitor ownership and cleanup together. |
| `nomarchy-update-status` | Hidden compatibility helper that clears the shell update indicator. `nomarchy-update` clears it directly now; an update started by an older `nomarchy-update` still calls this after its upgrade. | **Temporary.** Keep only for updates started before the change. |
| `nomarchy-update-confirm` | Gum confirmation copy for `nomarchy update`. | **Question.** Could be inlined into `nomarchy-update`; separate file only helps keep copy isolated. |
| `nomarchy-update-dev` | Fast-forwards the active dev-linked checkout from its configured upstream; no-ops for package-backed installs. | **Keep.** Runs before package updates so a checkout conflict stops the update before system mutation. |
| `nomarchy-update-keyring` | Ensures the repository keyring (`nomarchy-keyring`) and Arch keyring are current before the main transaction. A missing Nomarchy key is fetched from `pkgs1`/`pkgs2.nomarchy.dev/nomarchy.gpg` and trusted only by its fingerprint. | **Keep, but review.** It uses targeted `pacman -Sy` for keyring bootstrapping; acceptable for this special case but should remain tightly scoped. |
| `nomarchy-update-system-pkgs` | Runs `nomarchy-update-pacman -Syu --noconfirm` with `--overwrite '/usr/share/nomarchy/*'`, capturing stderr to a report file; on failure it execs `nomarchy-update-system-pkgs-when-conflicted`. | **Keep for now.** Small leaf command, clear/testable. |
| `nomarchy-update-system-pkgs-when-conflicted` | Hidden conflict handler: quarantines unowned conflicting files under `/var/lib/nomarchy/replaced`, retries the upgrade once, restores files the upgrade didn't claim, and hands package-vs-package conflicts to an interactive pacman run (never under `-y`). | **Keep internal/hidden.** Keeps conflict recovery out of the happy path. |
| `nomarchy-update-pkg-prune` | Trims the pacman cache to two versions per package (`paccache -rk2`) before the snapshot, keeping the offline downgrade path while capping snapshot growth. | **Keep internal/hidden.** |
| `nomarchy-update-requires-free-space` | Aborts the update below a 10 GiB free-space threshold on `/`; silently skipped when free space cannot be determined; `NOMARCHY_UPDATE_FORCE=1` bypasses. | **Keep internal/hidden.** |
| `nomarchy-migrate` | Public migration command. Waits for pacman, then runs all pending migrations for the current user. Supports `--pending`. | **Keep.** This replaces the discarded `nomarchy-update-user-finalize` name and no longer needs `--force`. |
| `nomarchy-update-pacman-guard` | ALPM pre-transaction guard that aborts direct `pacman -Syu` style upgrades unless Nomarchy set `NOMARCHY_UPDATE_PACMAN=1` or the user explicitly set `NOMARCHY_ALLOW_DIRECT_PACMAN=1`. | **Keep internal/hidden.** This is what nudges users back to `nomarchy update`. |
| `nomarchy-update-pacman` | Hidden helper that runs a guard-approved pacman transaction as a PID 1 scope (`systemd-run --scope`) so a mid-transaction systemd reexec cannot kill it; runs pacman directly when not booted under systemd. | **Keep internal/hidden.** Single place that owns how Nomarchy invokes pacman for system mutation. |
| `nomarchy-migrate-notify` | Internal login-time notification helper. Uses `nomarchy-migrate --pending` and shows a notification only when this user has pending migrations. | **Keep internal/hidden.** Clear name now that the public command is `nomarchy-migrate`. |
| `nomarchy-update-user-notify` | Hidden compatibility wrapper for `nomarchy-migrate-notify`. | **Temporary.** Keep only for old callers. |
| `nomarchy-update-available` | Update checker for the shell widget. The update itself clears the widget instead of rechecking. | **Keep.** Could eventually be renamed `nomarchy-update-check`, but current name matches widget semantics. |
| `nomarchy-update-aur-pkgs` | Updates AUR packages with `yay -Sua` if foreign packages exist and AUR is reachable. | **Question.** Nomarchy is package-backed now, but users may still install AUR packages. Keep for now. |
| `nomarchy-update-mise` | Runs `MISE_MINIMUM_RELEASE_AGE=0 mise up` for mise-managed tools — the override of mise's release-age cooldown is the point. | **Keep.** Mise-managed tools are intentionally part of the blessed update path. |
| `nomarchy-update-orphan-pkgs` | Lists orphans and prompts before removal unless passed `-y`, as the update pipeline does; standalone noninteractive mode only reports. | **Keep for now.** Automates cleanup during updates and supports standalone review. |
| `nomarchy-update-analyze-logs` | Scans `/tmp/nomarchy-update.log` for known failure patterns, currently initramfs generation. | **Keep/expand.** Useful safety net; should grow only for high-signal checks. |
| `nomarchy-update-boot` | Hidden helper that runs the platform's `update-verify` lifecycle operation through `nomarchy-lifecycle-dispatch`, with `sudo` only when the platform implements it. | **Keep internal/hidden.** Keeps platform boot checks out of the pipeline and stubbable in tests. |
| `nomarchy-update-restart` | Restarts components selected by `restart-*-required` markers, always restarts the shell, and prompts for reboot after kernel/Hyprland updates. Internal phase flags let the update finish sudo-capable restarts before user hooks and defer only the unprivileged reboot prompt. | **Keep.** Important final step; may eventually include service-restart checks. |
| `nomarchy-update-firmware` | Manual firmware update command using fwupd. Not part of the normal update pipeline. | **Keep separate.** Firmware is not a routine system update step. |
| `nomarchy-update-time` | Restarts `systemd-timesyncd`. | **Question.** Not really an update command. Consider renaming/moving under system/time maintenance. |

## Closed decisions

1. **Migrations run per-user from the update pipeline**
   - `nomarchy update` runs `nomarchy-migrate` after pacman finishes.
   - Package-time migration runners do not apply migrations inside pacman.
   - Every user has per-user migration markers, and migrations must be
     idempotent when they repair machine-wide state.

2. **Migration notification naming**
   - The real helper is `nomarchy-migrate-notify`, started by
     `nomarchy-migrate-notify.service`.
   - `nomarchy-update-user-notify` remains only as a hidden compatibility wrapper.

3. **Update pipeline ownership**
   - `nomarchy-update` owns the full update pipeline now.

4. **Mise remains in the blessed update path**
   - `nomarchy-update-mise` intentionally runs as part of `nomarchy update`.

5. **Orphan cleanup stays in the update path for now**
   - It is prompt-only and never removes packages noninteractively.

6. **Direct pacman user follow-up is based on actual migration state**
   - Direct `sudo pacman -Syu` no longer uses a fake user-update marker.
   - User notifications are shown only when `nomarchy-migrate --pending` finds
     missing per-user migration state.

## Remaining concerns

1. **Pacman guard scope**
   - The guard detects direct pacman sysupgrade invocations and allows Nomarchy
     commands that set `NOMARCHY_UPDATE_PACMAN=1`.
   - We may regret blocking some legitimate package-manager frontends or
     maintenance flows. Keep an eye on what should be allowed versus redirected
     to `nomarchy update`.

2. **Pacnew/pacsave handling is still missing**
   - Package-backed Nomarchy should warn about or help process `.pacnew` and
     `.pacsave` files after updates.
