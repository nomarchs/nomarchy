if true; then
  cat <<-EOF | sudo tee /etc/nomarchy/indented.conf >/dev/null
	helper=$HOME/.local/share/nomarchy/bin/nomarchy-agent
	EOF
fi
