# sshpod test workspace

This example exercises sshpod with rootless Podman, a writable Dev Container
workspace, lifecycle hooks, and an interactive shell with an infrastructure
toolchain. It uses a released sshpod binary, so you don't need to build
sshpod or install Rust.

## Requirements

Run everything on the Linux host that runs Podman, as your regular account
without `sudo`. The host needs:

- sshpod (`>= 0.6.0`), installed as described in the next section
- rootless Podman
- [`@devcontainers/cli`](https://github.com/devcontainers/cli) (`>= 0.92.0`, `devcontainer` on `PATH`), required for the Dev Container Features declared in `.devcontainer/devcontainer.json`
- [Just](https://github.com/casey/just), to run the automated test
- util-linux `script` and `timeout`, for the automated test. On Fedora,
  `script` is in the `util-linux-script` package. On Fedora Atomic, install it
  with `rpm-ostree install util-linux-script`.
- outbound access to pull the base image and to download Debian packages,
  Mise tools, and Python dependencies

Check that Podman runs rootless. The command should print `true`.

```sh
podman info --format '{{.Host.Security.Rootless}}'
```

On SELinux hosts such as Fedora, the `workspaceMount` in
`.devcontainer/devcontainer.json` uses the `z` option. It relabels the
checkout so the container can read it. Without it, the creation hook fails
with `Permission denied`. Podman ignores the option where SELinux is
disabled.

## Install sshpod

Choose one of the following methods.

**Mise (recommended).** Mise downloads the prebuilt release binary, so
nothing is compiled. Install sshpod globally:

```sh
mise use -g github:sshpod/sshpod@0.6.0
```

Or add it to your global Mise configuration, `~/.config/mise/config.toml`,
and run `mise install`:

```toml
[tools]
"github:sshpod/sshpod" = "0.6.0"
```

Don't add sshpod to this checkout's `mise.toml`. That file defines the
toolchain that is installed **inside the container**.

Pin the version as shown. If your Mise configuration sets
`minimum_release_age`, `latest` can resolve to an older release.

**Cargo.** This builds sshpod from crates.io and needs the Rust toolchain:

```sh
cargo install sshpod --locked
```

**Release packages.** Download a `.deb`, `.rpm`, or `.tar.gz` package from
the [sshpod releases](https://github.com/sshpod/sshpod/releases) page.

Confirm that sshpod is on your `PATH`:

```sh
sshpod --version
```

To test another build, such as a local sshpod checkout, set `SSHPOD_BIN` to
its executable. The `just` recipes and `./scripts/dev-up` use it in place of
the `sshpod` command on your `PATH`.

## Run the automated test

From the test checkout on the Linux host, run:

```sh
just test
```

The test registers a `local` provider in a temporary config directory, so it
doesn't change your sshpod configuration. It checks the writable checkout,
interactive attach, stop/start, the local Ansible playbook, and the OpenTofu
example, and then deletes the container. Run `just check` separately to lint
the scripts with ShellCheck.

To run the same verification against a remote Linux host over SSH (cloning the
repository directly on the remote host and cleaning up with `delete --purge`),
run:

```sh
just test-ssh your-ssh-alias
# Or pass an SSH Git URL explicitly:
just test-ssh your-ssh-alias git@github.com:sshpod/test.git
```

To verify the optional `sshpod-agent` integration (`status --health`,
`monitor --once`, `--sshpod-agent` embedded SSH, and shared host-key switching
back to native OpenSSH `--stdio`), run:

```sh
just test-agent
```

## 1. Connect to the Linux host for manual testing

From your client machine, connect as the user who will run Podman. Replace
`your-ssh-alias` with the host alias or `user@hostname` you normally use.

```sh
ssh your-ssh-alias
```

Run the next commands **in that SSH terminal on the Linux host**, in the test
checkout. In this workflow, sshpod uses a **local** provider because Podman
runs on the same machine as the sshpod command. The first start takes longer
while the creation hook installs the toolchain.

## 2. Register the provider and start

Register a local provider named `local` once. `./scripts/dev-up` uses this
provider by default. To use a different registered provider, set
`SSHPOD_PROVIDER`.

```sh
sshpod provider add local --type local
```

To start a new workspace with live output from the provisioning script, run:

```sh
./scripts/dev-up --verbose
```

To rerun provisioning for an existing workspace with live output, use
`./scripts/dev-up --rebuild --verbose`. Rebuilding replaces the container's
writable layer and preserves the bind-mounted checkout.

Check the workspace from the host terminal.

```sh
sshpod status sshpod-test --provider local
```

Look for `State: running`. The base image can emit a metadata warning.
The example sets its container and session users explicitly.

## 3. Run the smoke check and open a shell

From the Linux host terminal, run the optional smoke check. It should print
`Workspace checks passed in /workspaces/sshpod-test` after verifying the
workspace directory, the non-root user, the create and start hooks, and
write access to the checkout.

```sh
sshpod exec sshpod-test --provider local -- ./scripts/smoke
sshpod ssh sshpod-test --provider local
```

You are now **inside the container**. Run these commands to check your
location and user, then exit back to the host terminal.

```sh
pwd
id -un
exit
```

Expect `/workspaces/sshpod-test` and `vscode`. The session opens in Zsh,
which loads the Slick prompt from the default dotfiles. Back on the host, check that
opening the shell ran the attach hook.

```sh
sshpod exec sshpod-test --provider local -- ./scripts/smoke --attached
```

## 4. Restart or clean up

To check that the same workspace starts again, stop it, rerun the launcher,
and repeat the smoke check.

```sh
sshpod down sshpod-test --provider local
./scripts/dev-up
sshpod exec sshpod-test --provider local -- ./scripts/smoke
```

When you finish testing, remove the container. Edits in the mounted checkout
remain on the host.

```sh
sshpod delete sshpod-test --provider local
```

## Try the infrastructure tools

Run these from the project directory **inside the container**.

```sh
mise run env
mise run ansible:check
mise run tofu:check
```

The Ansible task runs the included playbook against localhost in check mode.
The OpenTofu task checks formatting and validates the included configuration.
These examples need no cloud credentials. For your own playbook, pass its
path with `mise run ansible:check -- path/to/playbook.yml`. The container also
includes `kubectl`, Helm, Vault, SOPS, `psql`, `valkey-cli`, Tig, and Neovim.

## Optional Git and dotfiles helpers

Inside the container, set `GIT_USER_NAME` and `GIT_USER_EMAIL` and run
`./.devcontainer/configure-git.sh` to set the container user's Git identity.

The creation hook installs Chezmoi through Mise and applies the
[`sshpod/dotfiles`](https://github.com/sshpod/dotfiles) dotfiles.
To use another dotfiles repository, export `DEVPOD_DOTFILES` on the provider
before starting a new workspace or rebuilding. To reapply the configured
dotfiles and run the Git identity check from inside the container, run:

```sh
chezmoi --config .devcontainer/chezmoi.toml apply
```

## Git-first workflow: run local or remote without a manual clone

One of the main advantages of sshpod is that your code can stay in Git (for
example `git@github.com:sshpod/test.git`) without maintaining manual clones on
your laptop. Pass the repository URL directly to `sshpod up`, and sshpod clones
it into a managed checkout under `~/.local/share/sshpod/workspaces/` on
whichever provider you target—locally or on a remote Linux host over SSH.

> **Note:** Both providers need Git, rootless Podman, and `@devcontainers/cli`
> (`>= 0.92.0`) for the Features declared in `.devcontainer/devcontainer.json`.

### Option A: Local provider directly from Git

Register a local provider once and start the workspace from any directory:

```sh
sshpod provider add local --type local

sshpod up git@github.com:sshpod/test.git --provider local --name sshpod-test \
  --allow cap-add:NET_RAW \
  --allow selinux-label-disable \
  --allow raw-run-args

sshpod status sshpod-test --provider local
sshpod exec sshpod-test --provider local -- ./scripts/smoke
sshpod ssh sshpod-test --provider local
```

Update a clean managed checkout or tear down both the container and the managed
clone when finished:

```sh
sshpod pull sshpod-test --provider local
sshpod delete sshpod-test --provider local --purge
```

### Option B: Remote SSH provider directly from Git (with Herdr persistence)

Register any Linux server or VM from your `~/.ssh/config`, verify it with
`doctor`, and launch the exact same repository remotely—nothing needs to be
cloned on your laptop:

```sh
sshpod provider add vm --type ssh --host your-ssh-alias
sshpod doctor --provider vm

sshpod up git@github.com:sshpod/test.git --provider vm --name sshpod-test \
  --allow cap-add:NET_RAW \
  --allow selinux-label-disable \
  --allow raw-run-args

sshpod status sshpod-test --provider vm
sshpod exec sshpod-test --provider vm -- ./scripts/smoke
sshpod ssh sshpod-test --provider vm
```

Because the pod runs on the remote Linux host (with `"shutdownAction": "none"`),
it keeps running when your laptop sleeps, disconnects, or powers off. Pair it
with [Herdr](https://herdr.dev) to keep interactive terminal and coding-agent
sessions open across reboots and reconnects:

- **Container-side Herdr via native OpenSSH `--stdio` (works out of the box —
  this repo installs `openssh-server` and persists its Ed25519 host key in
  `sshpod-test-sshd-host-keys`, with no background `sshd` daemon or `socat`):**
  authorize your agent's public keys, write the managed `Host` entry into
  `~/.ssh/sshpod` (add `Include ~/.ssh/sshpod` at the top of `~/.ssh/config`
  once), and add the container alias directly to Herdr:

```sh
sshpod ssh-config sshpod-test --provider vm --forward-agent --authorize-agent --check
herdr machine add sshpod-test.vm.sshpod
```

- **Or host-side Herdr:** add the remote Linux host to Herdr, then attach to the
  running container inside a Herdr pane (`podman exec -it` or `sshpod ssh` if
  sshpod is installed on the host):

```sh
herdr machine add your-ssh-alias
```

When you are done on the remote host, stop the pod or remove both the container
and its managed remote checkout:

```sh
sshpod down sshpod-test --provider vm
sshpod delete sshpod-test --provider vm --purge
```

---

## Full CLI & Dev Container testing reference (`sshpod 0.6.0`)

This section indexes every command listed in `sshpod -h` and explains how `.devcontainer/devcontainer.json` exercises the options supported by `sshpod 0.6.0`.

### Index

1. [Configuration profiles & options summary](#1-configuration-profiles--options-summary)
2. [Providers & preflight (`provider`, `doctor`, `check`)](#2-providers--preflight-provider-doctor-check)
3. [Workspace lifecycle (`up`, `list`, `status`, `logs`, `down`, `rebuild`, `pull`, `delete`)](#3-workspace-lifecycle-up-list-status-logs-down-rebuild-pull-delete)
4. [Sessions & access (`ssh`, `exec`, `customizations`, `ssh-config`)](#4-sessions--access-ssh-exec-customizations-ssh-config)
5. [Port publishing & forwarding (`appPort`, `forward`)](#5-port-publishing--forwarding-appport-forward)
6. [Session secrets (`secret map/unmap/maps`, `secret put/rm`, `status --secrets`)](#6-session-secrets-secret-mapunmapmaps-secret-putrm-status---secrets)
7. [Host-network profile & `--config` selection](#7-host-network-profile--config-selection)

### 1. Configuration profiles & options summary

| Profile | Path | Purpose | Required `--allow` grants |
| --- | --- | --- | --- |
| Primary (default) | `.devcontainer/devcontainer.json` | Exercises all compatible `sshpod 0.6.0` properties (OCI + local `features` including Feature `remoteEnv`, `overrideFeatureInstallOrder`, `init`, `capAdd`, `securityOpt`, vetted `runArgs`, `mounts` including persistent `sshd -i` host-key volume, `remoteEnv`, `userEnvProbe`, `forwardPorts`, `portsAttributes`, `otherPortsAttributes`, `appPort`, `hostRequirements`, all lifecycle hooks, `waitFor`, `customizations`, `secrets` metadata) plus automatic UID mapping (`--recover`). | `cap-add:NET_RAW`, `selinux-label-disable`, `raw-run-args` |
| Host network | `.devcontainer/host-net/devcontainer.json` | Exercises `--config`, `--network=host`, and `--userns=keep-id` (kept separate because `--network=host` is mutually exclusive with `forwardPorts`/`appPort`/`forward`, and `--userns=keep-id` disables `--recover`). | `host-network`, `cap-add:NET_RAW`, `selinux-label-disable` |

Notes on `.devcontainer/devcontainer.json`:

- Uses `"type=tmpfs,destination=/run/user/1000,tmpfs-size=128m,tmpfs-mode=0700,U=true"` and `"type=tmpfs,destination=/run/secrets,tmpfs-size=16m,tmpfs-mode=0700,U=true"` in `"mounts"` (`runArgs` only accepts typed runtime flags and vetted raw options), plus `"type=tmpfs,destination=/tmp,tmpfs-mode=1777"` so `/tmp` keeps sticky `1777` permissions after multi-Feature Podman builds.
- Uses an OCI Feature (`ghcr.io/devcontainers/features/github-cli:1`) and a local Feature (`./local-tools` in `.devcontainer/local-tools/`, which also sets `remoteEnv` `LOCAL_FEATURE_ENV` verified by `./scripts/smoke` and pre-creates nested volume parent directories owned by `vscode`). Install `@devcontainers/cli` (`>= 0.92.0`) on the provider before running `up`.
- Automatic client secret file delivery uses `sshpod secret map` under `/run/sshpod-secrets/files/`; one-time manual delivery uses `sshpod secret put` under `/run/secrets/`.
- Uses top-level `init`, `capAdd`, and `securityOpt`, vetted `runArgs` (`--shm-size`, `--pids-limit`, `--ulimit`, `--hostname`), and omits `--network=host` and `--userns=keep-id` so `forwardPorts`, `appPort`, `sshpod forward`, and `--recover` all work out of the box.
- Keeps `SSHPOD_TEST_PROFILE`, `SSHPOD_TEST_WORKSPACE`, `post-attach.sh`, and `DEVPOD_DOTFILES`/`SSHPOD_SETUP_LOG` compatible with `./scripts/smoke`; use `sshpod ssh --git-identity` / `sshpod exec --git-identity` to supply Git identity per session.

To avoid passing `--allow` on every `up`/`rebuild`, you can persist grants per provider in `$XDG_CONFIG_HOME/sshpod/config.yaml` (or `~/.config/sshpod/config.yaml`):

```yaml
providers:
  local:
    type: local
    allow:
      - cap-add:NET_RAW
      - selinux-label-disable
      - raw-run-args
```

### 2. Providers & preflight (`provider`, `doctor`, `check`)

```sh
# Register and inspect providers
sshpod provider add local --type local
sshpod provider add vm --type ssh --host <ssh-alias> --podman podman
sshpod provider list
sshpod provider list --output json

# Check local Podman and provider readiness
sshpod doctor
sshpod doctor --provider local
sshpod doctor --provider local --output json

# Validate primary and nested Dev Container configs statically + against a provider
sshpod check
sshpod check --provider local
sshpod check --config .devcontainer/host-net/devcontainer.json --provider local
```

### 3. Workspace lifecycle (`up`, `list`, `status`, `logs`, `down`, `rebuild`, `pull`, `delete`)

```sh
# Create and start with one-run approvals and optional agent forwarding
sshpod up sshpod-test --provider local \
  --allow cap-add:NET_RAW \
  --allow selinux-label-disable \
  --allow raw-run-args \
  --forward-agent

# List workspaces and inspect status (text + JSON) and provisioning logs
sshpod list
sshpod list --output json
sshpod status sshpod-test --provider local
sshpod status sshpod-test --provider local --output json
sshpod logs sshpod-test --provider local

# Stop, resume, and rebuild
sshpod down sshpod-test --provider local
sshpod up sshpod-test --provider local
sshpod rebuild sshpod-test --provider local \
  --allow cap-add:NET_RAW \
  --allow selinux-label-disable \
  --allow raw-run-args

# Managed Git checkout options on local or SSH providers (--repo, --name, --ref, --subdir, pull, delete --purge)
sshpod up git@github.com:sshpod/test.git --provider local --name sshpod-test --ref main
sshpod up git@github.com:sshpod/test.git --provider vm --name sshpod-test --ref main
sshpod pull sshpod-test --provider vm --forward-agent
sshpod delete sshpod-test --provider vm --purge
```

### 4. Sessions & access (`ssh`, `exec`, `customizations`, `ssh-config`)

```sh
# Run one-off commands with env overrides, Git identity, and agent forwarding
sshpod exec sshpod-test --provider local -- ./scripts/smoke
sshpod exec sshpod-test --provider local --env DEMO_VAR=hello -- printenv DEMO_VAR
sshpod exec sshpod-test --provider local --git-identity -- git config --list --show-origin
sshpod exec sshpod-test --provider local --forward-agent -- ssh-add -l
sshpod exec sshpod-test --provider local --no-forward-agent -- env

# Interactive shell (including auto-start from stopped state)
sshpod ssh sshpod-test --provider local --start --git-identity

# Recovery session (only when devcontainer.json fails to parse/validate; requires automatic UID mapping)
sshpod ssh sshpod-test --provider local --recover
sshpod exec sshpod-test --provider local --recover -- head -n 5 .devcontainer/devcontainer.json

# Inspect tool customizations JSON
sshpod customizations sshpod-test --provider local
sshpod customizations sshpod-test --provider local --tool vscode

# Manage an OpenSSH Host entry in ~/.ssh/sshpod using native sshd -i (default --stdio, auto-detected user)
sshpod ssh-config sshpod-test --provider local --forward-agent --authorize-agent --check

# Print the raw Host block to stdout without modifying ~/.ssh/sshpod, or remove it later
sshpod ssh-config sshpod-test --provider local --stdout --check
sshpod ssh-config sshpod-test --provider local --remove

# Or relay to an existing loopback SSH server (--port)
sshpod ssh-config sshpod-test --provider local --port 22 --user vscode --stdout --check
```

### 5. Port publishing & forwarding (`appPort`, `forward`)

Start a test HTTP listener inside the container on port `8080`:

```sh
sshpod exec sshpod-test --provider local -- python3 -m http.server 8080 --bind 127.0.0.1
```

In a second terminal on the client:

```sh
# 1) appPort: reaches container 8080 via provider loopback 127.0.0.1:18081
curl -I http://127.0.0.1:18081

# 2) forward: forward all declared forwardPorts (8080 and 3000)
sshpod forward sshpod-test --provider local

# 3) forward: explicit LOCAL:REMOTE mapping with custom close-wait (1-30s)
sshpod forward sshpod-test --provider local --close-wait 10 18080:8080
```

### 6. Session secrets (`secret map/unmap/maps`, `secret put/rm`, `status --secrets`)

**Automatic startup mappings** (delivered to `/run/sshpod-secrets/files/<name>` before container hooks):

```sh
# Create a temporary test file on the client and map it
printf 'test-vault-secret\n' > /tmp/test-vault-key
sshpod secret map sshpod-test /tmp/test-vault-key --to /run/sshpod-secrets/files/ansible-vault-key --provider local
sshpod secret maps sshpod-test --provider local

# Rebuild once if the container was created before any mapping existed, then verify
sshpod rebuild sshpod-test --provider local \
  --allow cap-add:NET_RAW \
  --allow selinux-label-disable \
  --allow raw-run-args
sshpod status sshpod-test --provider local --secrets
sshpod exec sshpod-test --provider local -- ls -la /run/sshpod-secrets/files/ansible-vault-key

# Remove mapping and reconcile
sshpod secret unmap sshpod-test --to /run/sshpod-secrets/files/ansible-vault-key --provider local
sshpod up sshpod-test --provider local
```

**One-time manual delivery** (delivered to the `/run/secrets` tmpfs declared in `mounts`):

```sh
sshpod secret put sshpod-test /tmp/test-vault-key --to /run/secrets/ansible --provider local
sshpod status sshpod-test --provider local --secrets --output json
sshpod exec sshpod-test --provider local -- ls -la /run/secrets/ansible
sshpod secret rm sshpod-test --to /run/secrets/ansible --provider local
rm -f /tmp/test-vault-key
```

### 7. Host-network profile & `--config` selection

```sh
sshpod up sshpod-hostnet --provider local \
  --config .devcontainer/host-net/devcontainer.json \
  --allow host-network \
  --allow cap-add:NET_RAW \
  --allow selinux-label-disable

sshpod status sshpod-hostnet --provider local
sshpod delete sshpod-hostnet --provider local
```

### Cleanup

```sh
sshpod delete sshpod-test --provider local
sshpod provider delete local
```
