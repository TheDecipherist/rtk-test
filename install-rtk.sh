#!/usr/bin/env bash
# Installs RTK binary to ~/.local/bin
set -euo pipefail

INSTALL_DIR="$HOME/.local/bin"
mkdir -p "$INSTALL_DIR"

echo "==> Installing RTK..."
curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh | sh

if ! command -v rtk &>/dev/null; then
  export PATH="$INSTALL_DIR:$PATH"
fi

rtk --version
echo "==> RTK installed successfully"
