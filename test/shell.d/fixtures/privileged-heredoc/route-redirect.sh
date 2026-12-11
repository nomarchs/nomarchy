# A plain redirect into /etc, no sudo: the command re-execs itself as root.
cat >/etc/nomarchy/agent.conf <<EOF
helper=$HOME/.local/share/nomarchy/bin/nomarchy-agent
EOF
