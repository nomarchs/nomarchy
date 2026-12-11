mask=$((1 << bits))

cat >/etc/nomarchy/agent.conf <<EOF
helper=$HOME/.local/share/nomarchy/bin/nomarchy-agent
EOF
