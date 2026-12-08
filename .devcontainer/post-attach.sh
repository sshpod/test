#!/bin/sh
set -eu

umask 077
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/sshpod-test"
touch "$state_dir/attached"
