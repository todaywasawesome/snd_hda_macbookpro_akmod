#!/bin/bash
# Fix PipeWire and audio permissions for all users on Bazzite
# Bazzite masks PipeWire sockets by default, and /dev/snd devices
# require audio group membership. Run this as root:
#   sudo bash fix-pipewire-all-users.sh
#
# This script:
# 1. Iterates over all non-system users (UID >= 1000)
# 2. Adds each user to the audio group (needed for /dev/snd access)
# 3. Enables loginctl linger so their user services start on login
# 4. Unmasks PipeWire services and sockets
# 5. Enables and starts PipeWire, PipeWire-Pulse, and WirePlumber
# 6. Verifies the services are active

set -e

# Ensure audio group exists
groupadd -f audio

# Find all non-system users (UID >= 1000, excluding nobody)
USERS=$(awk -F: '$3 >= 1000 && $3 < 65534 && $1 != "nobody" {print $1}' /etc/passwd)

for USER in $USERS; do
    USER_ID=$(id -u "$USER")
    RUNTIME_DIR="/run/user/$USER_ID"

    echo "=== Fixing audio for user $USER (ID=$USER_ID) ==="

    # Add user to audio group for /dev/snd device access
    usermod -aG audio "$USER" 2>/dev/null || true
    echo "  Added to audio group"

    # Enable linger so user services start on login
    loginctl enable-linger "$USER" 2>/dev/null || true

    # Create runtime directory if it doesn't exist
    mkdir -p "$RUNTIME_DIR" 2>/dev/null || true
    chown "$USER:$USER" "$RUNTIME_DIR" 2>/dev/null || true
    chmod 700 "$RUNTIME_DIR" 2>/dev/null || true

    # Unmask and enable PipeWire services as the user
    sudo -u "$USER" bash -c "
        export XDG_RUNTIME_DIR=$RUNTIME_DIR
        echo '  Unmasking PipeWire services and sockets...'
        systemctl --user unmask pipewire pipewire-pulse wireplumber pipewire.socket pipewire-pulse.socket 2>/dev/null || true
        echo '  Enabling and starting PipeWire services...'
        systemctl --user enable --now pipewire pipewire-pulse wireplumber 2>/dev/null || true
        echo '  Service status:'
        systemctl --user is-active pipewire pipewire-pulse wireplumber 2>/dev/null || true
    "

    echo ""
done

echo "=== All users processed ==="
echo "Users fixed: $USERS"
echo ""
echo "NOTE: Users must log out and back in for group changes and"
echo "PipeWire to detect ALSA devices in their active session."
