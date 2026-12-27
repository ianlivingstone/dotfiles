# Modular ZSH Configuration
# Load shell modules in the correct order
#
# Stowed to ~/.config/zsh/dotfiles.zsh and sourced from ~/.zshrc. ~/.zshrc itself
# is a real, untracked, machine-local file (written by `./dotfiles.sh install`), so
# installers that append to it never touch this repo.

# Derive the dotfiles directory from this file's real location (:A resolves the
# stow symlink): <repo>/zsh/.config/zsh/dotfiles.zsh -> <repo>
DOTFILES_DIR="${${(%):-%N}:A:h:h:h:h}"
SHELL_DIR="$DOTFILES_DIR/shell"

# Load utility functions
source "$SHELL_DIR/utils.sh"

# Core shell configuration (PATH, completion, basic settings)
source "$SHELL_DIR/core.sh"

# Command aliases  
source "$SHELL_DIR/aliases.sh"

# Programming language environments
source "$SHELL_DIR/languages.sh"

# Utility functions (load early so they're always available)
source "$SHELL_DIR/functions.sh"

# Jujutsu (jj) integration
if command -v jj &> /dev/null; then
    source "$SHELL_DIR/jj.sh"
fi

# Security validation (must run before agents)
# Note: This is now non-blocking - warnings shown but shell continues
source "$SHELL_DIR/security.sh"
if ! validate_key_security; then
    echo "⚠️  Security validation warnings detected (see above)"
    echo "💡 Run 'fix_security_permissions' to fix permission issues"
    echo "💡 Run 'security_status' to see detailed security status"
    echo ""
fi

# SSH and GPG agent management
source "$SHELL_DIR/agents.sh"

# Shell prompt and status (load last)
source "$SHELL_DIR/prompt.sh"
