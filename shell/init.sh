# env-baseline entry point. Sourced from ~/.bashrc and ~/.zshrc.
# Works in bash and zsh. Expects ENV_BASELINE to point at the repo folder.

: "${ENV_BASELINE:=$HOME/.env-baseline}"
export ENV_BASELINE

# Untracked personal values (see env.local.example). Exported to child processes.
if [ -f "$HOME/.env.local" ]; then
  set -a
  . "$HOME/.env.local"
  set +a
fi

. "$ENV_BASELINE/shell/env.sh"

# The rest is for interactive shells only.
case $- in
  *i*) ;;
  *) return 0 ;;
esac

. "$ENV_BASELINE/shell/ls_colors.sh"

if [ -n "${ZSH_VERSION:-}" ]; then
  . "$ENV_BASELINE/shell/zsh.zsh"
elif [ -n "${BASH_VERSION:-}" ]; then
  . "$ENV_BASELINE/shell/bash.bash"
fi

. "$ENV_BASELINE/shell/aliases.sh"
. "$ENV_BASELINE/shell/functions.sh"

if [ -n "${ZSH_VERSION:-}" ]; then
  . "$ENV_BASELINE/shell/shellfun.zsh"
fi

# fzf key bindings (Ctrl-R, Ctrl-T, Alt-C). Load last, so it wins over vi-mode Ctrl-R.
if command -v fzf >/dev/null 2>&1; then
  if [ -n "${ZSH_VERSION:-}" ]; then
    # fzf >= 0.48 has --zsh. Older distro builds ship the scripts in /usr/share.
    if _fzf_init=$(fzf --zsh 2>/dev/null); then
      eval "$_fzf_init"
    elif [ -f /usr/share/doc/fzf/examples/key-bindings.zsh ]; then
      . /usr/share/doc/fzf/examples/key-bindings.zsh
    fi
  else
    if _fzf_init=$(fzf --bash 2>/dev/null); then
      eval "$_fzf_init"
    elif [ -f /usr/share/doc/fzf/examples/key-bindings.bash ]; then
      . /usr/share/doc/fzf/examples/key-bindings.bash
    fi
  fi
  unset _fzf_init
fi
