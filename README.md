# dotfiles

Personal macOS development environment managed with Homebrew, GNU Stow, and a
small bootstrap script.

## New-machine setup

Prerequisites:

1. Install Homebrew from <https://brew.sh/>.
2. Clone this repository at the path expected by the shell startup files:

```bash
mkdir -p "$HOME/GitHub"
git clone https://github.com/GregoryHo/dotfiles.git "$HOME/GitHub/dotfiles"
cd "$HOME/GitHub/dotfiles"
```

Preview the complete installation without changing the machine:

```bash
./bootstrap.sh --dry-run
```

Then install dependencies, back up conflicts, deploy links, configure NVM, and
synchronize Neovim plugins:

```bash
./bootstrap.sh
```

The bootstrap is idempotent. Existing links into this repo are retained;
conflicting files are moved under `~/.dotfiles-backup/<timestamp>/` before GNU
Stow runs.

### Bootstrap options

```text
--dry-run          Print planned actions without changing the machine
--skip-brew        Skip brew bundle
--skip-node        Leave NVM, Node, and default-packages untouched
--skip-nvim-sync   Skip Neovim plugin synchronization
```

Dependencies are declared in [`Brewfile`](Brewfile). NVM is managed separately
under `~/.nvm`: on a new machine the bootstrap installs an NVM tag verified
against its immutable commit, links version-pinned `nvm-default-packages`, and
installs the latest LTS Node. An existing NVM default is preserved when its NVM
checkout matches the pinned commit; use `--skip-node` to leave a deliberately
different NVM installation untouched.

See [`docs/01-stow-deployment.md`](docs/01-stow-deployment.md) for the package
map and manual deployment details.

## Shell environment maintenance

- Shared environment exports live in `shell/.env.shared.sh` only.
- `zsh/.zprofile` and `zsh/.zshrc` both source `shell/.env.shared.sh` to cover login and non-login zsh sessions.
- `bash/.bash_profile` and `bash/.bashrc` both source `shell/.env.shared.sh` to cover login and non-login bash sessions.
- Optional bootstrap files (for example `~/.local/bin/env`, `~/.cargo/env`) must always be guarded with existence checks.
- `shell/.env.shared.sh` must remain idempotent (`DOTFILES_ENV_SHARED_LOADED`) because it can be sourced multiple times in one session.

## Verification

Run:

```bash
shell/test-bootstrap.sh
shell/test-shell-startup.sh
shell/test-terminal-parity.sh
```

These scripts verify the bootstrap contract, shared shell environment,
deployment links, idempotency, and terminal configuration parity.
