# sshpod test workspace

This example uses the files in your current checkout, including local edits.
It exercises rootless Podman, a writable Dev Container workspace, lifecycle
hooks, and an interactive shell with an infrastructure toolchain.

## Run the automated test

After SSHing into the Linux host, run these commands in the test checkout.

```sh
cd /home/devops/projects/sshpod/test
just test
```

The test builds sshpod from the sibling `../sshpod` checkout, then creates a
workspace with a temporary config. It checks the writable checkout,
interactive attach, stop/start, the local Ansible playbook, and the OpenTofu
example before deleting the container. It needs
Just, the Rust toolchain, rootless Podman, util-linux `script`, and `timeout`.
Run `just check` separately to lint the scripts with ShellCheck.

Run `just build` to compile without starting a workspace. The recipes use
that build automatically. To use the same binary in your own shell, run
`SSHPOD_BIN=$(just bin)` followed by `export SSHPOD_BIN`.

## 1. Connect to the Linux host for manual testing

From your client machine, connect as the user who will run Podman. Replace
`your-ssh-alias` with the host alias or `user@hostname` you normally use.

```sh
ssh your-ssh-alias
```

Run the next commands **in that SSH terminal on the Linux host**. In this
workflow, sshpod uses a **local** provider because Podman runs on the same
machine as the sshpod command. Use your regular account without `sudo`.
The host needs rootless Podman and outbound access to pull the base image
and download Debian packages, Mise tools, and Python dependencies. The first
start takes longer while the creation hook installs the toolchain.

```sh
cd /home/devops/projects/sshpod/test
podman info --format '{{.Host.Security.Rootless}}'
```

The Podman command should print `true`. You'll also need Just and the Rust
toolchain on the host.

## 2. Load the test settings, register the provider, and start

Load `.envrc` in the host terminal. It builds sshpod from `../sshpod`,
exports the binary path, and selects the `example-local` provider and
`$HOME/.config/sshpod-test-example` config directory.

```sh
. ./.envrc
"$SSHPOD_BIN" --version
```

If you use direnv with its shell hook enabled, run `direnv allow` once to load
these settings automatically when you enter this checkout.

Register the example provider once per test config directory. This recipe
loads `.envrc` itself, so you can also run it before loading the settings
in your host terminal.

```sh
just create-provider-example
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
"$SSHPOD_BIN" status sshpod-test --provider "$SSHPOD_PROVIDER"
```

Look for `State: running`. The base image can emit a metadata warning.
The example sets its container and session users explicitly.

## 3. Run the smoke check and open a shell

From the Linux host terminal, run the optional smoke check. It should print
`Workspace checks passed in /workspaces/sshpod-test` after verifying the
workspace directory, the non-root user, the create and start hooks, and
write access to the checkout.

```sh
"$SSHPOD_BIN" exec sshpod-test --provider "$SSHPOD_PROVIDER" -- ./scripts/smoke
"$SSHPOD_BIN" ssh sshpod-test --provider "$SSHPOD_PROVIDER"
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
"$SSHPOD_BIN" exec sshpod-test --provider "$SSHPOD_PROVIDER" -- ./scripts/smoke --attached
```

## 4. Restart or clean up

To check that the same workspace starts again, stop it, rerun the launcher,
and repeat the smoke check.

```sh
"$SSHPOD_BIN" down sshpod-test --provider "$SSHPOD_PROVIDER"
./scripts/dev-up
"$SSHPOD_BIN" exec sshpod-test --provider "$SSHPOD_PROVIDER" -- ./scripts/smoke
```

When you finish testing, remove the container. Edits in the mounted checkout
remain on the host.

```sh
"$SSHPOD_BIN" delete sshpod-test --provider "$SSHPOD_PROVIDER"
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
[`nbari/dotfiles-devpod`](https://github.com/nbari/dotfiles-devpod) dotfiles.
To use another dotfiles repository, export `DEVPOD_DOTFILES` on the provider
before starting a new workspace or rebuilding. To reapply the configured
dotfiles and run the Git identity check from inside the container, run:

```sh
chezmoi --config .devcontainer/chezmoi.toml apply
```

## Test a repository URL later

The launcher exercises the files in the current checkout. Once the example is
published, register an SSH provider from your client machine and try a fresh
workspace with `--repo`. The SSH host needs Git, rootless Podman, and access to
the repository and the image registry.

```sh
sshpod provider add example-ssh --type ssh --host your-ssh-alias
sshpod up sshpod-test --provider example-ssh --repo https://github.com/sshpod/test.git
sshpod exec sshpod-test --provider example-ssh -- ./scripts/smoke
```
