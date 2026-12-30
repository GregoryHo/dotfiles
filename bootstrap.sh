#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
BREWFILE="$ROOT_DIR/Brewfile"
EXPECTED_ROOT="$HOME/GitHub/dotfiles"
NVM_VERSION="v0.40.6"
NVM_COMMIT="b6cf55f6adf3b953d0e5e00a4049444e300e3af8"
HOME_STOW_PACKAGES=(bash fzf git tmux zsh)

DRY_RUN=0
SKIP_BREW=0
SKIP_NODE=0
SKIP_NVIM_SYNC=0
BACKUP_DIR=""
BACKUP_USED=0

usage() {
  cat <<'EOF'
Usage: ./bootstrap.sh [options]

Install Homebrew dependencies and deploy this repository's dotfiles.
The script is idempotent: links already pointing into this repo are retained,
while conflicting files are moved to a timestamped backup before deployment.

Options:
  --dry-run          Print every planned action without changing the machine
  --skip-brew        Skip `brew bundle`
  --skip-node        Leave NVM, Node, and nvm-default-packages untouched
  --skip-nvim-sync   Skip Neovim plugin synchronization and startup validation
  -h, --help         Show this help

Prerequisites:
  - macOS
  - Homebrew (https://brew.sh/)
  - clone location: ~/GitHub/dotfiles
EOF
}

log() {
  printf '[bootstrap] %s\n' "$*"
}

die() {
  printf '[bootstrap] ERROR: %s\n' "$*" >&2
  exit 1
}

print_command() {
  printf '+'
  printf ' %q' "$@"
  printf '\n'
}

run() {
  print_command "$@"
  if [[ "$DRY_RUN" -eq 0 ]]; then
    "$@"
  fi
}

canonical_path() {
  local path="$1"
  local dir base
  dir="$(dirname "$path")"
  base="$(basename "$path")"
  (cd "$dir" 2>/dev/null && printf '%s/%s\n' "$(pwd -P)" "$base")
}

link_points_to() {
  local target="$1"
  local source="$2"
  local link_value candidate target_path source_path

  [[ -L "$target" ]] || return 1
  link_value="$(readlink "$target")"
  if [[ "$link_value" = /* ]]; then
    candidate="$link_value"
  else
    candidate="$(dirname "$target")/$link_value"
  fi

  target_path="$(canonical_path "$candidate")" || return 1
  source_path="$(canonical_path "$source")" || return 1
  [[ "$target_path" == "$source_path" ]]
}

ensure_backup_dir() {
  if [[ -z "$BACKUP_DIR" ]]; then
    BACKUP_DIR="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)-$$"
  fi
  if [[ "$BACKUP_USED" -eq 0 ]]; then
    if [[ -e "$BACKUP_DIR" || -L "$BACKUP_DIR" ]]; then
      die "Refusing to reuse existing backup directory: $BACKUP_DIR"
    fi
    run mkdir -p "$(dirname "$BACKUP_DIR")"
    run mkdir "$BACKUP_DIR"
    BACKUP_USED=1
  fi
}

backup_conflict() {
  local target="$1"
  local source="$2"
  local relative destination

  if link_points_to "$target" "$source"; then
    return 0
  fi
  if [[ ! -e "$target" && ! -L "$target" ]]; then
    return 0
  fi

  ensure_backup_dir
  relative="${target#"$HOME"/}"
  destination="$BACKUP_DIR/$relative"
  if [[ -e "$destination" || -L "$destination" ]]; then
    die "Refusing to overwrite existing backup: $destination"
  fi
  run mkdir -p "$(dirname "$destination")"
  run mv "$target" "$destination"
}

ensure_link() {
  local source="$1"
  local target="$2"

  log "link: $source -> $target"
  backup_conflict "$target" "$source"
  if link_points_to "$target" "$source"; then
    return 0
  fi
  run mkdir -p "$(dirname "$target")"
  run ln -s "$source" "$target"
}

prepare_stow_targets() {
  local source target item

  for item in .bash_profile .bashrc; do
    source="$ROOT_DIR/bash/$item"
    target="$HOME/$item"
    backup_conflict "$target" "$source"
  done
  for item in .fzf.bash .fzf.zsh; do
    source="$ROOT_DIR/fzf/$item"
    target="$HOME/$item"
    backup_conflict "$target" "$source"
  done
  for item in .gitconfig .gitconfig-github .gitignore_global; do
    source="$ROOT_DIR/git/$item"
    target="$HOME/$item"
    backup_conflict "$target" "$source"
  done
  for item in .tmux.conf .tmux.conf.local; do
    source="$ROOT_DIR/tmux/$item"
    target="$HOME/$item"
    backup_conflict "$target" "$source"
  done
  for item in .zprofile .zsh_plugins.txt .zshrc .zshrc.local; do
    source="$ROOT_DIR/zsh/$item"
    target="$HOME/$item"
    backup_conflict "$target" "$source"
  done

  for source in "$ROOT_DIR"/config/*; do
    target="$HOME/.config/$(basename "$source")"
    backup_conflict "$target" "$source"
  done
}

setup_node() {
  local nvm_dir="$HOME/.nvm"
  local nvm_script="$HOME/.nvm/nvm.sh"
  local staging_dir="$HOME/.nvm.bootstrap.$$"
  local actual_commit

  if [[ "$SKIP_NODE" -eq 1 ]]; then
    log 'Skipping all NVM, Node, and nvm-default-packages changes.'
    return 0
  fi

  if [[ -s "$nvm_script" ]]; then
    if ! actual_commit="$(git -C "$nvm_dir" rev-parse HEAD 2>/dev/null)"; then
      if [[ "$DRY_RUN" -eq 1 ]]; then
        log "would stop because the existing NVM checkout at $nvm_dir cannot be verified"
        return 0
      fi
      die "Cannot verify existing NVM checkout at $nvm_dir; inspect it or rerun with --skip-node."
    fi
    if [[ "$actual_commit" != "$NVM_COMMIT" ]]; then
      if [[ "$DRY_RUN" -eq 1 ]]; then
        log "would stop because existing NVM commit $actual_commit does not match expected $NVM_COMMIT"
        return 0
      fi
      die "Existing NVM commit is $actual_commit, expected $NVM_COMMIT. Upgrade deliberately or rerun with --skip-node."
    fi
  fi

  if [[ "$SKIP_NODE" -eq 0 && ! -s "$nvm_script" ]]; then
    if [[ -e "$nvm_dir" || -L "$nvm_dir" ]]; then
      die "$nvm_dir exists but does not contain nvm.sh; move it aside or use --skip-node"
    fi
    if [[ -e "$staging_dir" || -L "$staging_dir" ]]; then
      die "Temporary NVM path already exists: $staging_dir"
    fi
    run git clone --branch "$NVM_VERSION" --depth 1 https://github.com/nvm-sh/nvm.git "$staging_dir"
    if [[ "$DRY_RUN" -eq 0 ]]; then
      actual_commit="$(git -C "$staging_dir" rev-parse HEAD)"
      [[ "$actual_commit" == "$NVM_COMMIT" ]] || \
        die "NVM verification failed: expected $NVM_COMMIT, got $actual_commit. Unverified checkout left at $staging_dir."
      run mv "$staging_dir" "$nvm_dir"
    fi
  fi

  ensure_link "$ROOT_DIR/nvm-default-packages" "$nvm_dir/default-packages"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ -s "$nvm_dir/alias/default" ]]; then
      log 'NVM default alias already exists and would be preserved.'
    else
      log 'would source the verified ~/.nvm/nvm.sh and install the latest LTS Node as default'
    fi
    return 0
  fi

  # shellcheck disable=SC1090
  . "$nvm_script" --no-use
  if [[ ! -s "$nvm_dir/alias/default" ]] || [[ "$(nvm version default)" == 'N/A' ]]; then
    log 'Installing the latest LTS Node and packages from nvm-default-packages...'
    nvm install --lts --latest-npm
    nvm alias default 'lts/*'
  else
    log "NVM default already resolves to $(nvm version default)."
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --skip-brew) SKIP_BREW=1 ;;
    --skip-node) SKIP_NODE=1 ;;
    --skip-nvim-sync) SKIP_NVIM_SYNC=1 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown option: $1 (run --help for usage)" ;;
  esac
  shift
done

[[ "$(uname -s)" == 'Darwin' ]] || die 'This bootstrap currently supports macOS only.'
EXPECTED_ROOT_RESOLVED="$(canonical_path "$EXPECTED_ROOT")" || die "Expected clone directory is not accessible: $EXPECTED_ROOT"
[[ "$ROOT_DIR" == "$EXPECTED_ROOT_RESOLVED" ]] || die "Clone this repo at $EXPECTED_ROOT; shell startup files source that path."
[[ -f "$BREWFILE" ]] || die "Missing $BREWFILE"

log "repo=$ROOT_DIR"
log "dry_run=$DRY_RUN"

if [[ "$SKIP_BREW" -eq 0 ]]; then
  command -v brew >/dev/null 2>&1 || die 'Homebrew is required. Install it from https://brew.sh/ and rerun.'
  run brew bundle --file="$BREWFILE"
else
  log 'Skipping brew bundle.'
fi

if [[ "$DRY_RUN" -eq 0 ]]; then
  command -v stow >/dev/null 2>&1 || die 'GNU Stow is missing; rerun without --skip-brew or install stow.'
fi

log 'Preparing deployment targets...'
prepare_stow_targets
run mkdir -p "$HOME/.config"

log 'Deploying GNU Stow packages...'
run stow -R -d "$ROOT_DIR" -t "$HOME" "${HOME_STOW_PACKAGES[@]}"
run stow -R -d "$ROOT_DIR" -t "$HOME/.config" config

log 'Linking manual targets...'
ensure_link "$ROOT_DIR/nvim" "$HOME/.config/nvim"
setup_node

if [[ "$SKIP_NVIM_SYNC" -eq 0 ]]; then
  if [[ "$DRY_RUN" -eq 0 ]]; then
    command -v nvim >/dev/null 2>&1 || die 'Neovim is missing; rerun without --skip-brew or install neovim.'
  fi
  log 'Synchronizing Neovim plugins...'
  run nvim --headless '+Lazy! sync' +qa
  run nvim --headless +qa
else
  log 'Skipping Neovim synchronization.'
fi

if [[ "$DRY_RUN" -eq 0 ]]; then
  log 'Running repository validation...'
  "$ROOT_DIR/shell/test-shell-startup.sh"
  "$ROOT_DIR/shell/test-terminal-parity.sh"
fi

if [[ "$BACKUP_USED" -eq 1 ]]; then
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "Conflicting files would be backed up to $BACKUP_DIR"
  else
    log "Conflicting files were backed up to $BACKUP_DIR"
  fi
fi
log 'Bootstrap complete. Open a new terminal or run: exec zsh -l'
