#!/bin/bash

# nomarchy:heredoc-expands paths=none -- review regression fixture
sudo tee /etc/nomarchy/review.conf >/dev/null <<EOF
ExecStart=${target:-$HOME/.local/bin/payload}
EOF
