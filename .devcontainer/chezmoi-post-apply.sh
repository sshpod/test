#!/bin/sh
set -eu

# Chezmoi also runs hooks during dry runs, so keep this check read-only.
if git config --global --get user.name >/dev/null &&
    git config --global --get user.email >/dev/null; then
    printf '%s\n' 'Git identity is configured in this container.'
else
    printf '%s\n' 'To configure a Git identity, run .devcontainer/configure-git.sh from the workspace.'
fi
