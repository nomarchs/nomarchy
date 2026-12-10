# Reporting Issues and Submitting PRs

Read this when the user wants to report an Nomarchy bug, suggest a feature, or
contribute a fix upstream.

Nomarchy lives at https://github.com/nomarchs/nomarchy. Route requests to the
right place:

- **Verified bugs** -> GitHub issues. Issues are for validated bugs only, not
  support requests.
- **Feature ideas and suggestions** ->
  https://github.com/nomarchs/nomarchy/discussions/categories/ideas
- **Support and "is this a bug?" questions** -> GitHub Discussions at
  https://github.com/nomarchs/nomarchy/discussions. Start here when the problem
  isn't clearly a bug in Nomarchy itself.

## Filing a Good Bug Report

The bug template asks for system details (CPU, GPU, Nomarchy version), a
description with steps to reproduce, and diagnostics. Gather them:

```bash
nomarchy version

# Generate the diagnostic log (also written to /tmp/nomarchy-debug.log)
nomarchy debug --no-sudo --print

# Interactive variant: `nomarchy debug` views the log or saves it as
# ./nomarchy-debug.log. Nothing is uploaded; attach the file to the issue.
```

**Capture the problem on screen.** A screenshot or short recording of the bug
is often worth more than the description — see [`capture.md`](capture.md) for
`nomarchy capture screenshot` and `nomarchy screenrecord`. Keep recordings short
and focused on the misbehavior. GitHub issue attachments are added by
drag-and-drop in the web form, so save the capture and hand the user the file
path to attach (`gh` cannot upload media).

For screen-recording failures specifically, rerun with
`NOMARCHY_SCREENRECORD_DEBUG=true` and attach `$XDG_RUNTIME_DIR/nomarchy-screenrecord.log` (or `${XDG_STATE_HOME:-$HOME/.local/state}/nomarchy/nomarchy-screenrecord.log` without a session runtime directory).

File the issue with `gh` when available:

```bash
gh issue create --repo nomarchs/nomarchy --title "..." --body "..."
```

Include: what happened, what was expected, steps to reproduce, system details,
the debug log URL (or attached log), and the capture.

## Submitting a PR

Never develop against `/usr/share/nomarchy`. Clone a working copy instead:

```bash
gh repo fork nomarchs/nomarchy --clone
cd nomarchy
```

Follow the repository's own `AGENTS.md` for style, testing, and commit
conventions — it is the authority on contributions. Keep commits atomic, run
`./test/all` before pushing, and open the PR with `gh pr create`. A PR that
fixes a visual problem should include before/after captures (again, see
[`capture.md`](capture.md)).
