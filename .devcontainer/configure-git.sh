#!/bin/sh
set -eu

if [ -z "${GIT_USER_NAME:-}" ] || [ -z "${GIT_USER_EMAIL:-}" ]; then
    printf '%s\n' 'Set GIT_USER_NAME and GIT_USER_EMAIL before running this script.' >&2
    exit 2
fi

git config --global user.name "$GIT_USER_NAME"
git config --global user.email "$GIT_USER_EMAIL"
