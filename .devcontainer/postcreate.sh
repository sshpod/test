#!/usr/bin/env bash
set -euo pipefail

workspace_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$workspace_dir"
export PATH="$HOME/.local/bin:$PATH"

if [[ -n "${SSHPOD_SETUP_LOG:-}" ]]; then
    if [[ ! "$SSHPOD_SETUP_LOG" =~ ^\.postcreate\.[[:alnum:]]{8}$ ]]; then
        printf '%s\n' 'Invalid setup log filename.' >&2
        exit 1
    fi
    log_file=".devcontainer/$SSHPOD_SETUP_LOG"
    if [[ ! -f "$log_file" || -L "$log_file" ]]; then
        printf '%s\n' 'Setup log file is missing or is a symlink.' >&2
        exit 1
    fi
    exec > >(tee -a -- "$log_file") 2>&1
fi

printf '%s\n' 'Installing Debian packages'
sudo apt-get update
sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    curl ca-certificates gnupg unzip zip xz-utils build-essential \
    pkg-config libssl-dev libffi-dev libbz2-dev libreadline-dev \
    libsqlite3-dev liblzma-dev zlib1g-dev openssh-client rsync \
    jq yq make git dnsutils iputils-ping libcap2-bin netcat-openbsd luarocks \
    neovim postgresql-client valkey-tools tig zsh

sudo setcap cap_net_raw+ep /usr/bin/ping
sudo chsh -s /usr/bin/zsh "$(id -un)"

mkdir -p "$HOME/.claude" "$HOME/.codex" "$HOME/.copilot" \
    "$HOME/.local/bin" "$HOME/.local/share/mise" "$HOME/.cache/mise" \
    "$HOME/.config/mise"
install -d -m 700 "$HOME/.ssh" "$HOME/.ssh/sockets"

printf '\n%s\n' 'Installing Mise tools'
if ! command -v mise >/dev/null 2>&1; then
    curl -fsSL https://mise.run | sh
fi
mise trust "$workspace_dir/mise.toml"
mise install

printf '\n%s\n' 'Installing Ansible and Python dependencies'
mise exec -- python -m pip install --upgrade pip
mise exec -- python -m pip install -r ansible/requirements.txt
mise reshim

# Login shells and zsh also need the shims when launched outside sshpod.
sudo tee /etc/profile.d/mise.sh >/dev/null <<'EOF'
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"
EOF
grep -qxF -f /etc/profile.d/mise.sh "$HOME/.zshenv" 2>/dev/null ||
    cat /etc/profile.d/mise.sh >> "$HOME/.zshenv"

# The checkout's .envrc selects host-side sshpod settings.
if [[ -f .envrc ]]; then
    mise exec -- direnv deny "$workspace_dir"
fi

printf '\n%s\n' 'Applying dotfiles with Chezmoi'
dotfiles_repo="${DEVPOD_DOTFILES:-https://github.com/nbari/dotfiles-devpod.git}"
mise exec -- chezmoi init --apply --force -- "$dotfiles_repo"

if [[ -n "${GIT_USER_NAME:-}" && -n "${GIT_USER_EMAIL:-}" ]]; then
    sh .devcontainer/configure-git.sh
fi

sh .devcontainer/chezmoi-post-apply.sh

umask 077
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/sshpod-test"
mkdir -p "$state_dir"
touch "$state_dir/created"
printf '\n%s\n' 'Workspace setup complete'
