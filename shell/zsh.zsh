# zsh-only setup: Oh My Zsh, plugins, vi mode, history.

# Load Oh My Zsh only if it is installed and not loaded already (for example by an existing ~/.zshrc).
export ZSH="${ZSH:-$HOME/.oh-my-zsh}"
if [[ -f "$ZSH/oh-my-zsh.sh" ]] && (( ! $+functions[omz] )); then
  ZSH_THEME="robbyrussell"
  CASE_SENSITIVE="true"
  HYPHEN_INSENSITIVE="true"
  zstyle ':omz:update' mode auto

  # Lightweight plugins only. Heavy interactive ones are deferred below.
  plugins=(git z)

  # Skip compaudit on every shell open (~25ms).
  ZSH_DISABLE_COMPFIX="true"

  # Do not load Homebrew formula completions (many scripts, slow). brew itself still works.
  fpath=(${fpath:#/opt/homebrew/share/zsh/site-functions})
  fpath=(${fpath:#/usr/local/share/zsh/site-functions})

  source "$ZSH/oh-my-zsh.sh"

  # Defer heavy interactive plugins until after the first prompt.
  _load_interactive_plugins() {
    local p="${ZSH_CUSTOM:-$ZSH/custom}/plugins"
    [[ -f "$p/zsh-autosuggestions/zsh-autosuggestions.zsh" ]] &&
      source "$p/zsh-autosuggestions/zsh-autosuggestions.zsh"
    # Must be last among widgets that wrap the line editor.
    [[ -f "$p/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]] &&
      source "$p/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
    add-zsh-hook -d precmd _load_interactive_plugins
    unset -f _load_interactive_plugins
  }
  autoload -Uz add-zsh-hook
  add-zsh-hook precmd _load_interactive_plugins
fi

# The Oh My Zsh git plugin defines "gd". aliases.sh/functions.sh define their own.
(( ${+aliases[gd]} )) && unalias gd

# vi mode, with Ctrl-R for history search (fzf replaces it if installed).
bindkey -v
bindkey '^r' history-incremental-search-backward

setopt EXTENDED_HISTORY
alias history='fc -il 1'

# fnm: switch Node version on cd when a .nvmrc / .node-version exists.
command -v fnm >/dev/null && eval "$(fnm env --use-on-cd --shell zsh)"
