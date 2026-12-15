#!/bin/sh
set -eu

printf '%s\n' "${MARKER:-sshpod-local-feature}" > /etc/sshpod-local-feature

# Pre-create nested volume parents and targets owned by vscode so rootless
# Podman does not create /home/vscode/.local or new volumes owned by root.
install -d -o vscode -g vscode \
    /home/vscode/.local \
    /home/vscode/.local/bin \
    /home/vscode/.local/share \
    /home/vscode/.local/share/mise \
    /home/vscode/.local/share/nvim \
    /home/vscode/.local/share/atuin \
    /home/vscode/.local/state \
    /home/vscode/.local/state/nvim \
    /home/vscode/.local/state/ssh \
    /home/vscode/.cache \
    /home/vscode/.cache/mise \
    /home/vscode/.cache/nvim \
    /home/vscode/.config \
    /home/vscode/.config/mise \
    /home/vscode/.codex \
    /home/vscode/.claude \
    /home/vscode/.copilot
install -d -m 0700 -o vscode -g vscode /home/vscode/.local/state/sshpod-sshd
