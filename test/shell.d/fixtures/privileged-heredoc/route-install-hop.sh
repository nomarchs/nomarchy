tmp=$(mktemp)

cat >"$tmp" <<EOF
#!/bin/bash
exec "$HOME/.local/share/nomarchy/bin/nomarchy-agent" "$@"
EOF

sudo install -m 0755 "$tmp" /usr/local/bin/nomarchy-agent-shim
