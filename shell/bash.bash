# bash-only setup: vi mode, history, prompt.

set -o vi
bind -m vi-insert '"\C-r": reverse-search-history'

shopt -s histappend checkwinsize
HISTSIZE=50000
HISTFILESIZE=100000
HISTCONTROL=ignoreboth
HISTTIMEFORMAT='%F %T  '

# Prompt in the style of the Oh My Zsh "robbyrussell" theme:
#   ➜  folder git:(branch) ✗
_baseline_git_prompt() {
  local branch
  branch=$(git symbolic-ref --short HEAD 2>/dev/null || git rev-parse --short HEAD 2>/dev/null) || return 0
  printf ' \001\033[1;34m\002git:(\001\033[31m\002%s\001\033[1;34m\002)' "$branch"
  if [ -n "$(git status --porcelain --ignore-submodules=dirty 2>/dev/null | head -n 1)" ]; then
    printf ' \001\033[33m\002✗'
  fi
  printf '\001\033[0m\002'
}
_baseline_prompt() {
  local status=$?
  local arrow='\[\033[1;32m\]➜'
  [ "$status" -ne 0 ] && arrow='\[\033[1;31m\]➜'
  PS1="${arrow}  \[\033[36m\]\W\[\033[0m\]\$(_baseline_git_prompt) "
}
case ";${PROMPT_COMMAND:-};" in
  *";_baseline_prompt;"*) ;;
  *) PROMPT_COMMAND="_baseline_prompt${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
esac

command -v fnm >/dev/null && eval "$(fnm env --use-on-cd --shell bash)"
