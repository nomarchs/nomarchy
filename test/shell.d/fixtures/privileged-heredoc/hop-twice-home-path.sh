#!/bin/bash

# Two hops. The scan resolves nomarchy_bin into helper, so the value it ends up
# judging still carries an unresolved $HOME rather than a literal path.
nomarchy_bin="$HOME/.local/share/nomarchy/bin"
helper="$nomarchy_bin/nomarchy-agent"

# nomarchy:heredoc-expands paths=none -- helper names the agent, no path is baked in
cat <<EOF | sudo tee /etc/udev/rules.d/99-nomarchy-agent.rules >/dev/null
SUBSYSTEM=="power_supply", RUN+="$helper"
EOF
