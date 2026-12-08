sshpod_source := absolute_path(justfile_directory() / "../sshpod")
build_dir := sshpod_source / "target"
export SSHPOD_BIN := build_dir / "debug/sshpod"

default:
    @just --list

# Build sshpod from the sibling checkout and use it in the recipes.
build:
    @cargo build --locked --manifest-path {{ quote(sshpod_source / "Cargo.toml") }} --target-dir {{ quote(build_dir) }}

# Build sshpod and print the executable path for export in your shell.
bin: build
    @printf '%s\n' "$SSHPOD_BIN"

# Register the local provider in the example config directory once.
create-provider-example:
    @. ./.envrc && "$SSHPOD_BIN" provider add "$SSHPOD_PROVIDER" --type local

# Lint the launcher, smoke check, and container hooks.
check:
    shellcheck scripts/dev-up scripts/smoke .devcontainer/postcreate.sh \
        .devcontainer/post-start.sh .devcontainer/post-attach.sh \
        .devcontainer/chezmoi-post-apply.sh .devcontainer/configure-git.sh

# Test create, attach, restart, and delete using rootless Podman.
test: build
    #!/bin/sh
    set -eu

    if [ "$(podman info --format '{{{{.Host.Security.Rootless}}')" != true ]; then
        printf '%s\n' 'Run this test as a user with working rootless Podman.' >&2
        exit 1
    fi

    XDG_CONFIG_HOME=$(mktemp -d /tmp/sshpod-example.XXXXXXXX)
    export XDG_CONFIG_HOME
    export SSHPOD_PROVIDER=local
    export DEVPOD_DOTFILES=
    suffix=$(printf '%s' "${XDG_CONFIG_HOME##*.}" | tr '[:upper:]' '[:lower:]')
    export test_workspace="sshpod-test-$suffix"

    cleanup() {
        if "$SSHPOD_BIN" delete "$test_workspace" --provider "$SSHPOD_PROVIDER"; then
            rm -f -- "$XDG_CONFIG_HOME/sshpod/config.yaml" "$XDG_CONFIG_HOME/sshpod/config.lock"
            rmdir -- "$XDG_CONFIG_HOME/sshpod" "$XDG_CONFIG_HOME"
        else
            printf 'Cleanup failed. Test config kept in %s\n' "$XDG_CONFIG_HOME" >&2
            return 1
        fi
    }

    "$SSHPOD_BIN" provider add "$SSHPOD_PROVIDER" --type local
    trap cleanup EXIT
    ./scripts/dev-up --verbose "$test_workspace"
    "$SSHPOD_BIN" status "$test_workspace" --provider "$SSHPOD_PROVIDER"
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- ./scripts/smoke
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- mise run env
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- slick --version
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- \
        sh -c 'test "$SHELL" = /usr/bin/zsh'
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- \
        sh -c 'test -s "$HOME/.zshrc" && test "$(chezmoi git -- remote get-url origin)" = https://github.com/nbari/dotfiles-devpod.git'
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- mise run ansible:check
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- mise run tofu:check

    printf '%s\n' 'exit 0' |
        SHELL=/bin/sh timeout 30 script -qec '"$SSHPOD_BIN" ssh "$test_workspace" --provider "$SSHPOD_PROVIDER"' /dev/null
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- ./scripts/smoke --attached

    # The next smoke check must see a fresh postStartCommand marker.
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- \
        sh -c 'rm -- "${XDG_STATE_HOME:-$HOME/.local/state}/sshpod-test/started"'
    "$SSHPOD_BIN" down "$test_workspace" --provider "$SSHPOD_PROVIDER"
    ./scripts/dev-up "$test_workspace"
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- ./scripts/smoke --attached

    trap - EXIT
    cleanup
