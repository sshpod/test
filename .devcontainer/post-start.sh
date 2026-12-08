#!/bin/sh
set -eu

umask 077
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/sshpod-test"
if [ ! -f "$state_dir/created" ]; then
    printf '%s\n' 'The postCreateCommand marker is missing. Rebuild the workspace.' >&2
    exit 1
fi
touch "$state_dir/started"
printf '%s\n' 'postStartCommand completed'
