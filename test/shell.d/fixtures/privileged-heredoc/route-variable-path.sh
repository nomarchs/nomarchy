DROP_IN=/etc/systemd/system/nomarchy-agent.service.d/override.conf

cat <<EOF | sudo tee "$DROP_IN" >/dev/null
[Service]
ExecStart=$NOMARCHY_PATH/bin/nomarchy-agent
EOF
