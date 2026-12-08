# Environment and PATH. Works in bash and zsh. Safe for non-interactive shells.

case "$(uname -s)" in
  Darwin) BASELINE_OS=macos ;;
  Linux)  BASELINE_OS=linux ;;
  *)      BASELINE_OS=other ;;
esac
export BASELINE_OS

# Add $1 to the front of PATH if it is a folder and not in PATH yet.
_baseline_path_prepend() {
  [ -d "$1" ] || return 0
  case ":$PATH:" in
    *":$1:"*) ;;
    *) PATH="$1:$PATH" ;;
  esac
}

# Homebrew (macOS Apple Silicon, macOS Intel, or Linuxbrew)
if [ -z "${HOMEBREW_PREFIX:-}" ]; then
  for _brew in /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew; do
    if [ -x "$_brew" ]; then
      eval "$("$_brew" shellenv)"
      break
    fi
  done
  unset _brew
fi
export HOMEBREW_NO_ENV_HINTS=1

_baseline_path_prepend "$HOME/.local/bin"

# Language toolchains: load their env files only if they are installed.
[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"
[ -f "$HOME/.deno/env" ] && . "$HOME/.deno/env"
[ -f "$HOME/.ghcup/env" ] && . "$HOME/.ghcup/env"

# pnpm
if [ "$BASELINE_OS" = macos ]; then
  export PNPM_HOME="$HOME/Library/pnpm"
else
  export PNPM_HOME="${XDG_DATA_HOME:-$HOME/.local/share}/pnpm"
fi
_baseline_path_prepend "$PNPM_HOME"
_baseline_path_prepend "$PNPM_HOME/bin"

# fnm (Node version manager). The Linux installer puts it here.
_baseline_path_prepend "${XDG_DATA_HOME:-$HOME/.local/share}/fnm"

export PATH

# Editor: $EDITOR from ~/.env.local wins, then nvim, vim, vi.
if [ -z "${EDITOR:-}" ]; then
  for _ed in nvim vim vi; do
    if command -v "$_ed" >/dev/null 2>&1; then
      EDITOR=$_ed
      break
    fi
  done
  unset _ed
fi
export EDITOR
export VISUAL="${VISUAL:-$EDITOR}"

# Debian/Ubuntu ship bat as "batcat".
if command -v bat >/dev/null 2>&1; then
  _BAT=bat
elif command -v batcat >/dev/null 2>&1; then
  _BAT=batcat
else
  _BAT=
fi

export LESS="-iRFXMx4"
export PAGER=less
if [ -n "$_BAT" ]; then
  export MANPAGER="sh -c 'col -bx | $_BAT -l man -p'"
  export MANROFFOPT="-c"
  export LESSOPEN="| $_BAT %s"
  export BAT_PAGER=less
fi

export GIT_MERGE_AUTOEDIT=no

# Persistent node REPL history, sloppy mode like browsers.
export NODE_REPL_HISTORY="$HOME/.node_history"
export NODE_REPL_MODE=sloppy
