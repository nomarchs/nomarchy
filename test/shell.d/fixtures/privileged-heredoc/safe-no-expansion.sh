cat <<EOF | sudo tee /etc/udev/rules.d/99-nomarchy.rules >/dev/null
SUBSYSTEM=="power_supply", ATTR{type}=="Mains", RUN+="/usr/bin/nomarchy-powerprofiles-set"
EOF
