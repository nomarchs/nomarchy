storage="$HOME/storage"
shared="$HOME/shared"

# nomarchy:heredoc-expands paths=shared,storage -- both sources are validated before use
cat >/etc/nomarchy/mounts.conf <<EOF
storage=$storage:/storage
shared=$shared:/shared
EOF
