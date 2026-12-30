# GNU Stow Deployment

Symlink-based dotfile management where each top-level directory is an
independently deployable package.

## Why

Dotfiles need to live in a git repo but tools expect them in `$HOME` or
`~/.config/`. Copying files loses the git link. Manual symlinks don't scale.
GNU Stow automates the mapping: each directory becomes a "package" whose
contents are symlinked relative to a target directory. Since this repo lives in
`~/GitHub/dotfiles/` (not directly under `$HOME`), all stow commands require
`-t $HOME` to target the home directory.

## How It Works

Stow treats each top-level directory as a package. Running `stow -t $HOME zsh`
from the repo root creates symlinks in `$HOME` for every file inside `zsh/`:

```
stow -t $HOME zsh
  zsh/.zprofile  ──▶  ~/.zprofile
  zsh/.zshrc     ──▶  ~/.zshrc
```

### Package Map

```
dotfiles/                        $HOME
├── bash/                        │
│   ├── .bash_profile   ─────────┼──▶  ~/.bash_profile
│   └── .bashrc         ─────────┼──▶  ~/.bashrc
├── config/                      │
│   ├── alacritty/      ─────────┼──▶  ~/.config/alacritty/
│   ├── ghostty/        ─────────┼──▶  ~/.config/ghostty/
│   ├── lazygit/        ─────────┼──▶  ~/.config/lazygit/
│   ├── tmux-powerline/ ─────────┼──▶  ~/.config/tmux-powerline/
│   ├── karabiner/      ─────────┼──▶  ~/.config/karabiner/
│   ├── neofetch/       ─────────┼──▶  ~/.config/neofetch/
│   └── menus/          ─────────┼──▶  ~/.config/menus/
├── fzf/                         │
│   ├── .fzf.zsh       ─────────┼──▶  ~/.fzf.zsh
│   └── .fzf.bash      ─────────┼──▶  ~/.fzf.bash
├── git/                         │
│   ├── .gitconfig      ─────────┼──▶  ~/.gitconfig
│   └── .gitconfig-github ───────┼──▶  ~/.gitconfig-github
├── nvim/                        │
│   └── (entire tree)   ── ln ───┼──▶  ~/.config/nvim/  (manual symlink)
├── tmux/                        │
│   └── .tmux.conf.local ───────┼──▶  ~/.tmux.conf.local
├── vim/                         │
│   ├── .vimrc          ─────────┼──▶  ~/.vimrc
│   ├── .vimrc.bundles  ─────────┼──▶  ~/.vimrc.bundles
│   └── coc-settings.json ──────┼──▶  ~/.vim/coc-settings.json
├── zsh/                         │
│   ├── .zprofile       ─────────┼──▶  ~/.zprofile
│   └── .zshrc          ─────────┼──▶  ~/.zshrc
│                                │
├── shell/   ◀── NOT STOWED      │
│   └── .env.shared.sh          │   (sourced directly by path)
│                                │
└── docs/    ◀── NOT STOWED      │
    └── (you are here)           │
```

### The `config/` Package Needs a Different Target

The `config/` package is the one exception in the layout: it does **not** map
into `$HOME`, it maps into `$HOME/.config/`. Stow does not preserve the
`config/` directory level for you — it strips the package's top level and
places each child at the target. So `-t $HOME` would put `~/alacritty`,
`~/lazygit`, `~/starship.toml`, etc. directly in `$HOME` (wrong).

The correct invocation passes `$HOME/.config` as the target:

```
stow -t "$HOME/.config" config

dotfiles/config/alacritty/   ──▶  ~/.config/alacritty/   (directory symlink)
dotfiles/config/lazygit/     ──▶  ~/.config/lazygit/     (directory symlink)
dotfiles/config/starship.toml ──▶ ~/.config/starship.toml (file symlink)
```

Directory entries (`alacritty/`, `lazygit/`, `tmux-powerline/`) become
**directory symlinks**, so editing any file inside edits the repo copy
directly. File entries (`starship.toml`) become individual file symlinks.

### Manual Symlinks

Not everything is stow-managed. Some packages need non-standard target paths:

```
nvim/                  ── ln -s ──▶  ~/.config/nvim       (entire directory)
nvm-default-packages   ── ln -s ──▶  ~/.nvm/default-packages
```

Neovim's config must live at `~/.config/nvim/` but the package has `init.lua`
at its root (no `.config/nvim` subpath), so a direct directory symlink is used
instead of stow. Similarly, `nvm-default-packages` targets `~/.nvm/`, which is
outside `$HOME`'s direct children.

### Why `shell/` Is Not Stowed

`shell/.env.shared.sh` is sourced by absolute path from every startup file:

```bash
[ -f "$HOME/GitHub/dotfiles/shell/.env.shared.sh" ] && \
  . "$HOME/GitHub/dotfiles/shell/.env.shared.sh"
```

It doesn't need to appear in `$HOME` — it's a shared library, not a user-facing
config file. Stowing it would create `~/.env.shared.sh`, which is misleading.

## Commands

The supported new-machine entry point is the repository bootstrap. It installs
all formulas from `Brewfile`, backs up conflicts, runs Stow with the correct
targets, creates the manual links, sets up NVM/Node when needed, and validates
the result.

```bash
# Preview without side effects
./bootstrap.sh --dry-run

# Complete installation
./bootstrap.sh
```

Manual deployment remains available for focused maintenance:

```bash
# Deploy default Stow packages. `config` needs a different target because XDG
# configs live in ~/.config, not ~.
stow -R -t "$HOME"         bash fzf git tmux zsh
stow -R -t "$HOME/.config" config

# Re-deploy a single package
stow -R -t "$HOME" zsh

# Dry run a single package
stow -n -v -t "$HOME" zsh

# Manual symlinks (not Stow-managed)
ln -s ~/GitHub/dotfiles/nvim ~/.config/nvim
ln -s ~/GitHub/dotfiles/nvm-default-packages ~/.nvm/default-packages
```

The default bootstrap intentionally does not deploy the legacy `vim/` package:
its `coc-settings.json` needs the non-standard target
`~/.vim/coc-settings.json`. Neovim is deployed only through the manual
`~/.config/nvim` directory link, never with `stow -t "$HOME" nvim`.

## Key Files

| File | Role |
|------|------|
| `Brewfile` | Declarative Homebrew dependency inventory |
| `bootstrap.sh` | Idempotent new-machine installation and validation |
| `bash/`, `fzf/`, `git/`, `tmux/`, `zsh/` | Default `$HOME` Stow packages |
| `config/` | XDG configs → `~/.config/` |
| `nvim/` | Manual directory link → `~/.config/nvim` |
| `shell/` | Sourced-only shared env (not stowed) |

## See Also

- [02-shell-environment.md](02-shell-environment.md) — how `shell/` is sourced
- [03-config-override-pattern.md](03-config-override-pattern.md) — base + `.local` layering
