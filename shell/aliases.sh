# Aliases. Works in bash and zsh.

_has() { command -v "$1" >/dev/null 2>&1; }

# Debian/Ubuntu rename some tools. Give them their usual names.
_has bat || { _has batcat && alias bat=batcat; }
_has fd || { _has fdfind && alias fd=fdfind; }

# ls: BSD ls (macOS) uses -G for color. GNU ls uses -G for "no group", so use --color.
if ls --color=auto -d . >/dev/null 2>&1; then
  alias ls='ls --color=auto'
  alias ll='ls -lAh'
  alias l='ls -lh'
else
  alias ll='ls -lGAh'
  alias l='ls -lGh'
fi

# Navigation and files
alias ..='cd ..'
alias prj='cd ~/Projects'
alias mkdir='mkdir -p'
# WARNING: rm always forces and recurses. No prompt, no undo.
alias rm='rm -rf --'
alias path='printf "%b\n" "${PATH//:/\\n}"'
alias tree="tree -I 'node_modules|dist|build|__pycache__|.pytest_cache|.git|venv|.venv' -C"

# Replacements for standard tools (only if installed)
_has rg && alias grep='rg'
{ _has bat || _has batcat; } && alias cat='bat -pp'
if _has nvim; then
  alias vi='nvim'
  alias vim='nvim'
fi

# Python
alias python='python3'
alias pip='pip3'
alias py='python'

# Git
alias gs='git status'
alias gp='git pull'
alias gf='git fetch'
alias gcam='git add --all && git commit --message'

# Node / JS
alias pn='pnpm'
alias cpa='jq .scripts package.json'
alias delnode='rm -rf node_modules package-lock.json yarn.lock'

# Network and ports
alias oports='sudo lsof -i :1-65535'
if [ "$BASELINE_OS" = linux ]; then
  alias ports='sudo ss -tulanp'
else
  alias ports='sudo lsof -iTCP -sTCP:LISTEN -n -P'
fi

# Edit and reload this baseline
alias bsh='$EDITOR "$ENV_BASELINE/shell/aliases.sh"'
alias bshr='. "$ENV_BASELINE/shell/aliases.sh"; . "$ENV_BASELINE/shell/functions.sh"'
alias sshconf='$EDITOR ~/.ssh/config'
