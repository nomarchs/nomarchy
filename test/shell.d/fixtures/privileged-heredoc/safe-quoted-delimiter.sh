cat <<'EOF' | sudo tee /etc/udev/rules.d/99-nomarchy.rules >/dev/null
SUBSYSTEM=="power_supply", RUN+="/usr/bin/nomarchy-powerprofiles-set $HOME"
EOF

cat <<"XML" | sudo tee /etc/nomarchy/agent.xml >/dev/null
<config path="$HOME/.local/share/nomarchy" />
XML
