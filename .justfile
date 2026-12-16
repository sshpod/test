# Use the installed sshpod; set SSHPOD_BIN to test another build.
export SSHPOD_BIN := env("SSHPOD_BIN", "sshpod")

default:
    @just --list

# Lint the launcher, smoke check, and container hooks.
check:
    shellcheck scripts/dev-up scripts/smoke .devcontainer/postcreate.sh \
        .devcontainer/post-start.sh .devcontainer/post-attach.sh \
        .devcontainer/chezmoi-post-apply.sh .devcontainer/configure-git.sh \
        .devcontainer/local-tools/install.sh

# Test create, attach, restart, and delete using rootless Podman.
test:
    #!/bin/sh
    set -eu

    if ! command -v "$SSHPOD_BIN" >/dev/null 2>&1; then
        printf 'sshpod executable not found (%s). Install sshpod or set SSHPOD_BIN.\n' "$SSHPOD_BIN" >&2
        exit 1
    fi
    for tool in podman devcontainer script timeout; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            printf '%s not found. See the README requirements.\n' "$tool" >&2
            exit 1
        fi
    done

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
            # The directory came from mktemp above and also holds sshpod's workspace logs.
            rm -rf -- "$XDG_CONFIG_HOME"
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
        sh -c 'test -s "$HOME/.zshrc" && test "$(chezmoi git -- remote get-url origin)" = https://github.com/sshpod/dotfiles.git'
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- mise run ansible:check
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$SSHPOD_PROVIDER" -- mise run tofu:check
    "$SSHPOD_BIN" ssh-config "$test_workspace" --provider "$SSHPOD_PROVIDER" --stdout --check >/dev/null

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

# Test create, smoke checks, restart, and delete --purge on a remote SSH provider.
test-ssh host repo="https://github.com/sshpod/test.git":
    #!/bin/sh
    set -eu

    if ! command -v "$SSHPOD_BIN" >/dev/null 2>&1; then
        printf 'sshpod executable not found (%s). Install sshpod or set SSHPOD_BIN.\n' "$SSHPOD_BIN" >&2
        exit 1
    fi

    XDG_CONFIG_HOME=$(mktemp -d /tmp/sshpod-ssh-example.XXXXXXXX)
    export XDG_CONFIG_HOME
    provider=remote-test
    suffix=$(printf '%s' "${XDG_CONFIG_HOME##*.}" | tr '[:upper:]' '[:lower:]')
    test_workspace="sshpod-test-$suffix"

    cleanup() {
        if "$SSHPOD_BIN" delete "$test_workspace" --provider "$provider" --purge --force; then
            rm -rf -- "$XDG_CONFIG_HOME"
        else
            printf 'Cleanup failed. Test config kept in %s\n' "$XDG_CONFIG_HOME" >&2
            return 1
        fi
    }

    "$SSHPOD_BIN" provider add "$provider" --type ssh --host "{{host}}"
    "$SSHPOD_BIN" doctor --provider "$provider"
    trap cleanup EXIT

    "$SSHPOD_BIN" up "{{repo}}" --provider "$provider" --name "$test_workspace" \
        --allow cap-add:NET_RAW \
        --allow selinux-label-disable \
        --allow raw-run-args
    "$SSHPOD_BIN" status "$test_workspace" --provider "$provider"
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$provider" -- ./scripts/smoke
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$provider" -- mise run env
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$provider" -- mise run ansible:check
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$provider" -- mise run tofu:check
    "$SSHPOD_BIN" ssh-config "$test_workspace" --provider "$provider" --stdout --check >/dev/null

    "$SSHPOD_BIN" down "$test_workspace" --provider "$provider"
    "$SSHPOD_BIN" up "$test_workspace" --provider "$provider"
    "$SSHPOD_BIN" exec "$test_workspace" --provider "$provider" -- ./scripts/smoke

    trap - EXIT
    cleanup

# Opt-in test for sshpod-agent fallback SSH, status --health, and monitor --once.
test-agent:
    #!/bin/sh
    set -eu

    if ! command -v "$SSHPOD_BIN" >/dev/null 2>&1; then
        printf 'sshpod executable not found (%s). Install sshpod or set SSHPOD_BIN.\n' "$SSHPOD_BIN" >&2
        exit 1
    fi
    for tool in podman devcontainer ssh ssh-keygen; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            printf '%s not found. See the README requirements.\n' "$tool" >&2
            exit 1
        fi
    done

    if [ "$(podman info --format '{{{{.Host.Security.Rootless}}')" != true ]; then
        printf '%s\n' 'Run this test as a user with working rootless Podman.' >&2
        exit 1
    fi

    XDG_CONFIG_HOME=$(mktemp -d /tmp/sshpod-agent-example.XXXXXXXX)
    export XDG_CONFIG_HOME
    export SSHPOD_PROVIDER=local
    export DEVPOD_DOTFILES=
    suffix=$(printf '%s' "${XDG_CONFIG_HOME##*.}" | tr '[:upper:]' '[:lower:]')
    test_workspace="sshpod-agent-test-$suffix"
    key_path="$XDG_CONFIG_HOME/id_ed25519"
    ssh_cfg="$XDG_CONFIG_HOME/sshpod-hosts"
    known_hosts="$XDG_CONFIG_HOME/known_hosts"
    alias="${test_workspace}.${SSHPOD_PROVIDER}.sshpod"

    cleanup() {
        if "$SSHPOD_BIN" delete "$test_workspace" --provider "$SSHPOD_PROVIDER"; then
            rm -rf -- "$XDG_CONFIG_HOME"
        else
            printf 'Cleanup failed. Test config kept in %s\n' "$XDG_CONFIG_HOME" >&2
            return 1
        fi
    }

    ssh-keygen -q -t ed25519 -N "" -f "$key_path"
    "$SSHPOD_BIN" provider add "$SSHPOD_PROVIDER" --type local
    trap cleanup EXIT
    ./scripts/dev-up "$test_workspace"

    "$SSHPOD_BIN" status "$test_workspace" --provider "$SSHPOD_PROVIDER" --health --output json |
        grep -q '"schema_version":1'
    "$SSHPOD_BIN" monitor "$test_workspace" --provider "$SSHPOD_PROVIDER" --once --output json |
        grep -q '"source":"sshpod:health"'

    "$SSHPOD_BIN" ssh-config "$test_workspace" --provider "$SSHPOD_PROVIDER" \
        --sshpod-agent --authorize-key "${key_path}.pub" --file "$ssh_cfg" --check
    ssh -F "$ssh_cfg" -i "$key_path" -o IdentitiesOnly=yes -o BatchMode=yes \
        -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=$known_hosts" \
        "$alias" 'printf "%s\n" "$SSHPOD"' | grep -qx 'true'

    # Switch back to native OpenSSH --stdio and verify the shared host key stays trusted.
    "$SSHPOD_BIN" ssh-config "$test_workspace" --provider "$SSHPOD_PROVIDER" \
        --stdio --file "$ssh_cfg" --check
    ssh -F "$ssh_cfg" -i "$key_path" -o IdentitiesOnly=yes -o BatchMode=yes \
        -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$known_hosts" \
        "$alias" 'echo openssh-shared-key-ok' | grep -qx 'openssh-shared-key-ok'

    trap - EXIT
    cleanup
