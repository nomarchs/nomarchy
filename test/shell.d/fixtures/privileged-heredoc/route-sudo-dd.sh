sudo dd status=none of=/etc/nomarchy/boot.conf <<EOF
cmdline=$boot_params
EOF
