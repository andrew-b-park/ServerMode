#!/bin/bash
set -euo pipefail

echo "ServerMode — One-Time Setup"
echo "============================"
echo ""
echo "This will add passwordless sudo rules for pmset, systemsetup, launchctl, and kickstart."
echo "You will be prompted for your admin password once."
echo ""

# Create sudoers file
SUDOERS_FILE="/etc/sudoers.d/servermode"
SUDOERS_CONTENT="%admin ALL=(ALL) NOPASSWD: /usr/bin/pmset
%admin ALL=(ALL) NOPASSWD: /usr/sbin/systemsetup
%admin ALL=(ALL) NOPASSWD: /bin/launchctl
%admin ALL=(ALL) NOPASSWD: /System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart"

echo "Creating $SUDOERS_FILE ..."
echo "$SUDOERS_CONTENT" | sudo tee "$SUDOERS_FILE" > /dev/null
sudo chmod 440 "$SUDOERS_FILE"

# Validate sudoers
if sudo visudo -c -f "$SUDOERS_FILE" 2>/dev/null; then
    echo "Sudoers file validated successfully."
else
    echo "ERROR: Sudoers file validation failed! Removing..."
    sudo rm -f "$SUDOERS_FILE"
    exit 1
fi

echo ""
echo "Setup complete. You can now run ServerMode without password prompts."
echo ""
echo "To undo, run: sudo rm $SUDOERS_FILE"
