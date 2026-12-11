#!/bin/bash

cat <<EOF >/tmp/nomarchy-review-unit
[Service]
ExecStart=$HOME/.local/bin/payload
EOF
sudo install -m 644 /tmp/nomarchy-review-unit /etc/systemd/system/review.service
