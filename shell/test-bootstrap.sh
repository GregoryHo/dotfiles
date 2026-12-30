#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BREWFILE="$ROOT_DIR/Brewfile"
BOOTSTRAP="$ROOT_DIR/bootstrap.sh"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

contains() {
  local haystack="$1"
  local needle="$2"
  [[ "$haystack" == *"$needle"* ]]
}

printf '1) Validate Brewfile inventory...\n'
[[ -f "$BREWFILE" ]] || fail "Missing $BREWFILE"
for formula in stow antidote starship fzf fd tmux neovim lazygit git-delta gh git-lfs eza tree fastfetch ripgrep; do
  awk -v expected="brew \"$formula\"" '$0 == expected { found=1 } END { exit found ? 0 : 1 }' "$BREWFILE" || \
    fail "Brewfile is missing formula: $formula"
done

printf '2) Validate pinned Node bootstrap inputs...\n'
awk '$0 == "NVM_COMMIT=\"b6cf55f6adf3b953d0e5e00a4049444e300e3af8\"" { found=1 } END { exit found ? 0 : 1 }' "$BOOTSTRAP" || \
  fail 'bootstrap.sh must verify the immutable NVM v0.40.6 commit'
while IFS= read -r package; do
  [[ -z "$package" ]] && continue
  case "$package" in
    @*/*@*|*@*) ;;
    *) fail "nvm-default-packages entry is not version-pinned: $package" ;;
  esac
done < "$ROOT_DIR/nvm-default-packages"

printf '3) Validate bootstrap interface and syntax...\n'
[[ -x "$BOOTSTRAP" ]] || fail "$BOOTSTRAP must exist and be executable"
bash -n "$BOOTSTRAP"
help_output="$($BOOTSTRAP --help)"
contains "$help_output" '--dry-run' || fail 'Help is missing --dry-run'
contains "$help_output" '--skip-brew' || fail 'Help is missing --skip-brew'
contains "$help_output" '--skip-node' || fail 'Help is missing --skip-node'
contains "$help_output" '--skip-nvim-sync' || fail 'Help is missing --skip-nvim-sync'

printf '4) Validate side-effect-free dry run and deployment targets...\n'
dry_output="$(cd / && "$BOOTSTRAP" --dry-run)"
contains "$dry_output" "brew bundle --file=$BREWFILE" || fail 'Dry run does not include brew bundle'
contains "$dry_output" "stow -R -d $ROOT_DIR -t $HOME bash fzf git tmux zsh" || fail 'Dry run has the wrong HOME stow packages or depends on the caller cwd'
contains "$dry_output" "stow -R -d $ROOT_DIR -t $HOME/.config config" || fail 'Dry run has the wrong config target or depends on the caller cwd'
contains "$dry_output" "$ROOT_DIR/nvim -> $HOME/.config/nvim" || fail 'Dry run is missing the Neovim link'
contains "$dry_output" "$ROOT_DIR/nvm-default-packages -> $HOME/.nvm/default-packages" || fail 'Dry run is missing the NVM default-packages link'
if contains "$dry_output" "stow -R -d $ROOT_DIR -t $HOME nvim"; then
  fail 'Neovim must not be stowed into HOME'
fi
if contains "$dry_output" "stow -R -d $ROOT_DIR -t $HOME vim"; then
  fail 'Legacy Vim must not be deployed by the default bootstrap'
fi

printf '5) Validate bootstrap is repository-location aware...\n'
contains "$dry_output" "repo=$ROOT_DIR" || fail 'Dry run does not report the repository root'

printf '6) Validate isolated conflict backup and cwd-independent deployment...\n'
if command -v stow >/dev/null 2>&1; then
  sandbox="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-bootstrap-test.XXXXXX")"
  sandbox="$(cd "$sandbox" && pwd -P)"
  trap 'rm -rf "$sandbox"' EXIT
  fake_home="$sandbox/home"
  fake_repo="$fake_home/GitHub/dotfiles"
  mkdir -p "$fake_repo"
  cp -R "$ROOT_DIR/." "$fake_repo/"

  # A dry run must not invoke NVM even when nvm.sh exists but no default alias
  # has been configured yet.
  mkdir -p "$fake_home/.nvm"
  cat > "$fake_home/.nvm/nvm.sh" <<'EOF'
nvm() {
  case "${1:-}" in
    version) printf 'N/A\n' ;;
    install|alias) touch "$HOME/NVM_DRY_RUN_SIDE_EFFECT" ;;
  esac
}
EOF
  printf 'ORIGINAL_ZSHRC_MARKER\n' > "$fake_home/.zshrc"
  sandbox_dry_output="$(cd / && HOME="$fake_home" "$fake_repo/bootstrap.sh" --dry-run --skip-brew --skip-nvim-sync)"
  [[ ! -e "$fake_home/NVM_DRY_RUN_SIDE_EFFECT" ]] || fail 'Dry run executed NVM installation commands'
  contains "$sandbox_dry_output" 'Conflicting files would be backed up to' || fail 'Dry run does not describe the planned backup'
  if contains "$sandbox_dry_output" 'Conflicting files were backed up to'; then
    fail 'Dry run falsely claims that conflicts were already backed up'
  fi

  (cd / && HOME="$fake_home" "$fake_repo/bootstrap.sh" --skip-brew --skip-node --skip-nvim-sync) >/dev/null
  [[ -L "$fake_home/.zshrc" ]] || fail 'Sandbox ~/.zshrc was not deployed as a symlink'

  link_value="$(readlink "$fake_home/.zshrc")"
  if [[ "$link_value" = /* ]]; then
    resolved="$link_value"
  else
    resolved="$(cd "$(dirname "$fake_home/.zshrc")/$(dirname "$link_value")" && pwd -P)/$(basename "$link_value")"
  fi
  [[ "$resolved" == "$fake_repo/zsh/.zshrc" ]] || fail 'Sandbox Stow link points to the caller repo instead of the bootstrapped repo'

  backup_files=("$fake_home"/.dotfiles-backup/*/.zshrc)
  [[ -f "${backup_files[0]}" ]] || fail 'Conflicting ~/.zshrc was not backed up'
  [[ "$(sed -n '1p' "${backup_files[0]}")" == 'ORIGINAL_ZSHRC_MARKER' ]] || fail 'Backup did not preserve the conflicting file'

  # A failed immutable-commit check must never leave an nvm.sh at the trusted
  # ~/.nvm path where a later rerun would source it without verification.
  rm -rf "$fake_home/.nvm"
  (cd / && HOME="$fake_home" "$fake_repo/bootstrap.sh" --skip-brew --skip-node --skip-nvim-sync) >/dev/null
  [[ ! -e "$fake_home/.nvm" && ! -L "$fake_home/.nvm" ]] || fail '--skip-node created a partial ~/.nvm that blocks a later normal run'

  fake_bin="$sandbox/fake-bin"
  mkdir -p "$fake_bin"
  cat > "$fake_bin/git" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == 'clone' ]]; then
  destination="${@: -1}"
  mkdir -p "$destination"
  printf 'touch "$HOME/NVM_UNVERIFIED_SOURCE"\n' > "$destination/nvm.sh"
  exit 0
fi
if [[ "${1:-}" == '-C' ]]; then
  printf '0000000000000000000000000000000000000000\n'
  exit 0
fi
exit 1
EOF
  chmod +x "$fake_bin/git"
  set +e
  (cd / && HOME="$fake_home" PATH="$fake_bin:$PATH" "$fake_repo/bootstrap.sh" --skip-brew --skip-nvim-sync) >/dev/null 2>&1
  mismatch_rc=$?
  set -e
  [[ "$mismatch_rc" -ne 0 ]] || fail 'Bootstrap accepted an NVM checkout with the wrong commit'
  [[ ! -e "$fake_home/.nvm/nvm.sh" ]] || fail 'Failed NVM verification left an untrusted nvm.sh at ~/.nvm'
  [[ ! -e "$fake_home/NVM_UNVERIFIED_SOURCE" ]] || fail 'Bootstrap sourced NVM before commit verification'

  mkdir -p "$fake_home/.nvm"
  printf 'touch "$HOME/NVM_UNVERIFIED_SOURCE"\n' > "$fake_home/.nvm/nvm.sh"
  set +e
  (cd / && HOME="$fake_home" PATH="$fake_bin:$PATH" "$fake_repo/bootstrap.sh" --skip-brew --skip-nvim-sync) >/dev/null 2>&1
  existing_mismatch_rc=$?
  set -e
  [[ "$existing_mismatch_rc" -ne 0 ]] || fail 'Bootstrap accepted an existing NVM checkout with the wrong commit'
  [[ ! -e "$fake_home/NVM_UNVERIFIED_SOURCE" ]] || fail 'Bootstrap sourced an existing NVM checkout before commit verification'
else
  printf '  SKIP: stow is not installed yet\n'
fi

printf 'All bootstrap checks passed.\n'
