tmp=/tmp/nomarchy-generated
copy=$tmp
cat >"$tmp" <<EOF
command=$HOME/.local/share/nomarchy/bin/example
EOF
sudo install -m644 "$copy" /etc/nomarchy/example.conf
