# Command Metadata

Read this before adding or changing commands in `bin/`.

Commands in `bin/` can declare CLI metadata in comments near the top of the
file. `bin/nomarchy` scans the first 80 lines, and tests expect command metadata
to remain valid.

Supported metadata keys:

- `# nomarchy:group=...` - override the command group inferred from the filename
- `# nomarchy:name=...` - override the command name inferred from the filename
- `# nomarchy:summary=...` - short help text
- `# nomarchy:args=...` - usage arguments
- `# nomarchy:examples=...` - examples separated with ` | `
- `# nomarchy:alias=...` / `# nomarchy:aliases=...` - alternate routes
- `# nomarchy:hidden=true` - hide from default command listings
- `# nomarchy:requires-sudo=true` - mark commands that require sudo

Only use `nomarchy:examples` where there are args that need explaining.

Prefer explicit metadata for user-facing commands. Keep routes consistent with
the filename unless there is a deliberate alias or compatibility route.

Example:

```bash
# nomarchy:summary=Take a screenshot
# nomarchy:args=[smart|region|windows|fullscreen] [slurp|copy]
# nomarchy:examples=nomarchy screenshot | nomarchy capture screenshot region
```
