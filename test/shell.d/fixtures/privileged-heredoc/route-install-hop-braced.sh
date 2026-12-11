tmp=/tmp/nomarchy-generated
cat >"$tmp" <<EOF
command=$HOME/.local/share/nomarchy/bin/example
EOF
sudo install -m644 "${tmp}" /etc/nomarchy/example.conf
