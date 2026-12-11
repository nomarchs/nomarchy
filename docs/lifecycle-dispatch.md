# Lifecycle dispatch

Nomarchy owns the boot lifecycle flows: the owner wizard, account creation, LUKS discovery, retry journals, snapshots, the migration runner and the update flow. They, and system and user setup and a few app installers, call a small fixed set of operations through `bin/nomarchy-lifecycle-dispatch`, the one place a platform whose boot chain or setup Nomarchy can't drive generically would hook in. Nomarchy runs on x86 alone, which boots Limine with unified kernel images and keeps the generic path everywhere: no platform registers a package, and every dispatch call is a no-op.

## The command

```
nomarchy-lifecycle-dispatch <operation> [arguments...]
nomarchy-lifecycle-dispatch --resolve <operation>
```

The first form runs the operation. `--resolve` prints the entrypoint the operation would run, or nothing when the operation is a no-op on this machine. A caller uses it when a platform implementation would replace a generic step (see [Callers](#callers)).

| Situation | Run | `--resolve` |
| --- | --- | --- |
| Any operation in the fixed set, on x86 | no-op, exit 0 | prints nothing, exit 0 |
| No operation, or one outside the fixed set | exit 2 with usage | exit 2 |

The dispatcher runs as `bash -p`, so a root caller's `BASH_ENV` and exported functions run nothing in it, and it refuses an ordinary Bash launch.

## Operations

The set is fixed in the dispatcher; adding one is a change to Nomarchy.

| Operation | Caller |
| --- | --- |
| `provision-prepare`, `provision-commit`, `provision-verify` | `nomarchy-provision-owner` |
| `reset-prepare`, `reset-verify`, `reset-commit`, `reset-rollback` | `nomarchy-system-factory-reset` |
| `update-verify` | `nomarchy-update-boot` (`nomarchy update`) |
| `update-takeover` | `nomarchy-update-system-pkgs-when-conflicted` (`nomarchy update`) |
| `luks-slots` | `nomarchy-provision-owner`, `nomarchy-drive-password` |
| `setup-boot`, `setup-system` | `install/hardware/platform-setup.sh` |
| `setup-user` | `install/user/platform-setup.sh`, `nomarchy-provision-first-run` |
| `post-install`, `pre-remove` | `nomarchy-install-browser`, `nomarchy-install-gaming-steam`, `nomarchy-remove-gaming-steam` |
| `enable-fingerprint`, `disable-fingerprint` | `nomarchy-setup-security-fingerprint`, `nomarchy-remove-security-fingerprint` |

## Callers

A dispatch point takes one of two shapes:

- **A platform step with no generic counterpart:** `nomarchy-lifecycle-dispatch <operation> || fail`. On x86 it does nothing.
- **A platform implementation that replaces a generic step:** `--resolve <operation>`. A path means dispatch the operation, an empty result means run the generic step, and a failure fails closed. On x86 the result is always empty, so the generic step runs: the Limine UKI unlock callbacks in owner provisioning, the throwaway slot, keyfile in the Limine UKI, `limine-update` and `verify_limine_hashes` in factory reset, the file takeover in an update, and no extra `sudo` in an update or a disk password change.

## Platform files

A platform's runtime package could describe its hardware in files under the platform root, `/usr/share/nomarchy-platform/`, without an operation and without a branch in Nomarchy's code: display hints, camera cutouts, audio nodes, key names and fingerprint readers (see [file-layout.md](file-layout.md#platform-root)). Nomarchy ships nothing in it, and a missing root or file means no platform additions. The root is fixed: no environment variable moves it, and a development checkout in `NOMARCHY_PATH` doesn't replace it. Its readers' tests run copies that read a fixture root (`platform_root_copy` in `base-test.sh`).

## Tests

- `test/shell.d/lifecycle-dispatch-test.sh` covers the refusal of an ordinary Bash launch, every operation being a no-op that resolves to nothing, and usage errors.
- The callers' own tests (`luks-rekey-journal-test.sh`, `factory-reset-dispatch-test.sh`, `update-boot-verify-test.sh`, `update-file-conflict-test.sh`, `drive-password-test.sh`, `platform-setup-test.sh`, `platform-app-hooks-test.sh`) run them through the real dispatcher with boot-package entrypoints on disk, which never run.
