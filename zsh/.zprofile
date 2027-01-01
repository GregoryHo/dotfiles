# Shared environment source of truth
[ -f "$HOME/GitHub/dotfiles/shell/.env.shared.sh" ] && . "$HOME/GitHub/dotfiles/shell/.env.shared.sh"

# OrbStack: command-line tools and integration
[ -f "$HOME/.orbstack/shell/init.zsh" ] && . "$HOME/.orbstack/shell/init.zsh"

# Machine-only login settings (lives in $HOME, NOT in repo)
[ -f "$HOME/.zprofile.local" ] && . "$HOME/.zprofile.local"
