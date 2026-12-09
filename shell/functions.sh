# Functions. Works in bash and zsh.
# "command x" skips the aliases (for example grep=rg, cat=bat, rm='rm -rf').

_has() { command -v "$1" >/dev/null 2>&1; }

# Read one line with a prefilled default. Sets REPLY.
_baseline_ask() {
  if [ -n "${ZSH_VERSION:-}" ]; then
    local _v="$2"
    vared -p "$1" -c _v
    REPLY=$_v
  else
    read -r -e -p "$1" -i "$2" REPLY
  fi
}

# Copy stdin to the clipboard: macOS, Wayland, X11, or OSC 52 (works over SSH in most terminals).
clip() {
  if _has pbcopy; then
    pbcopy
  elif [ -n "${WAYLAND_DISPLAY:-}" ] && _has wl-copy; then
    wl-copy
  elif [ -n "${DISPLAY:-}" ] && _has xclip; then
    xclip -selection clipboard
  elif [ -n "${DISPLAY:-}" ] && _has xsel; then
    xsel --clipboard --input
  else
    printf '\033]52;c;%s\a' "$(base64 | tr -d '\n')" >/dev/tty
  fi
}

# --- Files and search ---------------------------------------------------------

f() { find . -name "*$1*"; }

mcd() { command mkdir -p "$1" && cd "$1"; }

# searchtext [--full] <text>: fixed-string search. --full also searches hidden and ignored files.
searchtext() {
  local -a opts=(-n -F)
  if [ "${1-}" = "--full" ]; then
    opts+=(--hidden --no-ignore)
    shift
  fi
  if [ $# -eq 0 ]; then
    echo 'Usage: searchtext [--full] <text>' >&2
    return 2
  fi
  rg "${opts[@]}" -- "$*" .
}

# Find where an alias is defined.
falias() {
  if [ -z "${1:-}" ]; then
    echo "Usage: falias <aliasname>" >&2
    return 1
  fi
  rg -n "alias\s+$1(\s|=)" \
    ~/.zshrc ~/.zprofile ~/.zshenv ~/.bashrc ~/.bash_profile ~/.profile \
    "$ENV_BASELINE/shell" "${ZSH:-$HOME/.oh-my-zsh}" /etc/zsh* /etc/bash* \
    2>/dev/null
}

# --- Processes, ports, network -----------------------------------------------

onport() { lsof -t -i:"$1"; }

killp() { kill $(lsof -t -i:"$1") 2>/dev/null; }

envg() { env | rg -- "$1"; }

hgrep() { history | rg -A 3 -B 3 -- "$1"; }

# Print the local IP and copy it to the clipboard.
myip() {
  local ip
  if [ "$BASELINE_OS" = macos ]; then
    ip=$(ipconfig getifaddr en0 || ipconfig getifaddr en1)
  else
    # Ask the kernel which source address it would use. Sends no packets.
    ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "src") { print $(i + 1); exit }}')
  fi
  if [ -z "$ip" ]; then
    echo "No local IP found." >&2
    return 1
  fi
  printf '%s' "$ip" | clip
  echo "$ip"
}

# Scan a subnet: netscan <cidr>, or set NETSCAN_SUBNET in ~/.env.local.
netscan() {
  local subnet="${1:-${NETSCAN_SUBNET:-}}"
  if [ -z "$subnet" ]; then
    echo "Usage: netscan <cidr>  (or set NETSCAN_SUBNET in ~/.env.local)" >&2
    return 1
  fi
  sudo nmap -T5 "$subnet"
}

# Wake a machine on the LAN. Set WAKEWIN_MAC in ~/.env.local.
wakewin() {
  if [ -z "${WAKEWIN_MAC:-}" ]; then
    echo "Set WAKEWIN_MAC in ~/.env.local" >&2
    return 1
  fi
  wakeonlan "$WAKEWIN_MAC"
}

# Copy your SSH public key to the clipboard.
pubkey() {
  local k
  for k in ~/.ssh/id_ed25519.pub ~/.ssh/id_rsa.pub ~/.ssh/id_ecdsa.pub; do
    if [ -f "$k" ]; then
      clip <"$k"
      echo "=> $k copied to clipboard."
      return 0
    fi
  done
  echo "No public key found in ~/.ssh." >&2
  return 1
}

# --- Packages -----------------------------------------------------------------

# Update all packages.
steep() {
  if _has brew; then
    brew update && brew upgrade && brew cleanup
  elif _has apt-get; then
    sudo apt-get update && sudo apt-get upgrade -y && sudo apt-get autoremove -y
  else
    echo "No supported package manager found." >&2
    return 1
  fi
}

# --- Git ----------------------------------------------------------------------

# git diff. With no arguments, hide lock files and generated type files.
gd() {
  if [ $# -eq 0 ]; then
    git diff -- \
      ':(exclude)*yarn.lock' ':(exclude)*package-lock.json' ':(exclude)*pnpm-lock.yaml' \
      ':(exclude)*components.d.ts'
  else
    git diff "$@"
  fi
}

# --- Project shortcuts --------------------------------------------------------

# "up" runs the commands in ./.up (a per-project start script).
#   up             run ./.up
#   up -a [cmd]    add a command to ./.up
up() {
  local OPTIND=1 opt cmd
  while getopts ":a" opt; do
    case $opt in
      a)
        if [ ! -f .up ]; then
          printf 'No upfile found, creating it in current directory.\n\nSpecify "up" command:\n'
          _baseline_ask '> ' ''
          printf '%s\n' "$REPLY" >|.up
          return 0
        fi
        shift $((OPTIND - 1))
        cmd="$*"
        [ -n "$cmd" ] || cmd='code ./{*,*/*}.code-workspace'
        printf 'Specify up-command:\n'
        _baseline_ask '> ' "$cmd"
        printf '%s\n' "$REPLY" >>.up
        printf '\n\nCommand added. Current upfile:\n\n'
        command cat .up
        return 0
        ;;
    esac
  done

  if [ ! -f .up ]; then
    printf 'No upfile found. Add up-commands with\n> up -a\n'
    return 0
  fi
  printf 'Going up...'
  . ./.up
  printf 'Done.\n'
}

# "makedev" marks the current folder. "dev" goes there and shows the package.json scripts.
_BASELINE_DEV_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/env-baseline/devdir"

makedev() {
  command mkdir -p "$(dirname "$_BASELINE_DEV_FILE")"
  pwd >"$_BASELINE_DEV_FILE"
  echo "dev now goes to $(pwd)"
}

dev() {
  local dir
  if [ ! -f "$_BASELINE_DEV_FILE" ]; then
    echo "No dev folder yet. Run 'makedev' in a project folder." >&2
    return 1
  fi
  IFS= read -r dir <"$_BASELINE_DEV_FILE"
  cd "$dir" || return 1
  if [ -f package.json ] && _has jq; then
    echo "Available scripts:"
    jq -r '.scripts // {} | keys[] | "\t" + .' package.json
  fi
  printf '\nTo start dev environment, type:\n> up\n\n'
}

# RESHELL: reload your login shell in this terminal (same as: exec $SHELL).
RESHELL() { exec "${SHELL:-/bin/sh}"; }
