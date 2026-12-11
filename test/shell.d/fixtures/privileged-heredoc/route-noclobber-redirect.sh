# `>|` is a plain redirect with noclobber overridden, not a redirect into a pipe.
cat >|/etc/nomarchy/agent.conf <<EOF
helper=$HOME/.local/share/nomarchy/bin/nomarchy-agent
EOF
