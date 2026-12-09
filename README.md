# sshpod test workspace

This example exercises sshpod with rootless Podman, a writable Dev Container
workspace, lifecycle hooks, and an interactive shell with an infrastructure
toolchain. It uses a released sshpod binary, so you don't need to build
sshpod or install Rust.

## Requirements

Run everything on the Linux host that runs Podman, as your regular account
without `sudo`. The host needs:

- sshpod, installed as described in the next section
- rootless Podman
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
mise use -g github:sshpod/sshpod@0.3.0
```

Or add it to your global Mise configuration, `~/.config/mise/config.toml`,
and run `mise install`:

```toml
[tools]
"github:sshpod/sshpod" = "0.3.0"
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
