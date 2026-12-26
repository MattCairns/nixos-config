#!/usr/bin/env bash
set -euo pipefail

if [[ $(id -u) -ne 0 ]]; then
  echo "Run with sudo: sudo bash /home/matthew/nixos-config/scripts/enable-initrd-ssh.sh" >&2
  exit 1
fi

key=/persist/secrets/initrd/ssh_host_ed25519_key
install -d -m 0700 /persist/secrets/initrd
if [[ ! -e "$key" ]]; then
  ssh-keygen -q -t ed25519 -N '' -f "$key"
fi
chmod 0600 "$key"

nixos-rebuild boot --flake /home/matthew/nixos-config#desktop
echo "Initrd SSH host key fingerprint:"
ssh-keygen -lf "$key.pub"
echo "Boot configuration installed. It will take effect at the next boot."
