#!/usr/bin/env bash

set -euo pipefail

echo "Updating dotfiles..."

echo "Restowing files..."
stow .
sudo stow -t / root-symlinks

echo "Updating self-hosted services..."
./build-tabby-model.sh
systemctl --user daemon-reload
podman auto-update

echo "Update completed!"
