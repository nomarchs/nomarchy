# Set default XCompose that is triggered with Shift + CapsLock
tee ~/.XCompose >/dev/null <<EOF
# Run nomarchy-restart-xcompose to apply changes

# Include fast emoji access
include "/usr/share/nomarchy/default/xcompose"

# Identification
<Multi_key> <space> <n> : "$NOMARCHY_USER_NAME"
<Multi_key> <space> <e> : "$NOMARCHY_USER_EMAIL"
EOF
