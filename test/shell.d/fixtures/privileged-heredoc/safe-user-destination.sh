mkdir -p ~/.config/nomarchy

cat >~/.config/nomarchy/agent.conf <<EOF
helper=$HOME/.local/share/nomarchy/bin/nomarchy-agent
EOF

cat >"$HOME/.local/bin/nomarchy-shim" <<EOF
exec "$NOMARCHY_PATH/bin/nomarchy-agent" "$@"
EOF
