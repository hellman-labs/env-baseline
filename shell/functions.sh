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

# BSD ls has no --group-directories-first. Used as the ls alias when GNU ls and gls are missing.
# Lists directory contents with folders first, then files. Passes flags through to ls.
# -R / --recursive falls back to command ls so recursion still works.
_baseline_ls() {
  local arg endopts=0 show_self=0 recurse=0 list_all=0 list_almost=0
  local dir name entry_path header_needed=0 printed=0 exit_code=0 rc names
  local -a opts ops files dirs entries group

  opts=()
  ops=()
  for arg in "$@"; do
    if [ "$endopts" -eq 0 ]; then
      case "$arg" in
        --) endopts=1; continue ;;
        -*)
          opts+=("$arg")
          case "$arg" in
            --recursive) recurse=1 ;;
            --*) ;;
            -*[d]*) show_self=1 ;;
          esac
          case "$arg" in
            --*) ;;
            -*R*) recurse=1 ;;
          esac
          case "$arg" in
            --almost-all) list_almost=1 ;;
            --all) list_all=1 ;;
            --*) ;;
            -*A*) list_almost=1 ;;
            -*a*) list_all=1 ;;
          esac
          continue
          ;;
      esac
    fi
    ops+=("$arg")
  done
  [ ${#ops[@]} -eq 0 ] && ops=(.)

  # -d lists the named paths themselves. -R needs real recursion, which -d would stop.
  if [ "$show_self" -eq 1 ] || [ "$recurse" -eq 1 ]; then
    command ls "$@"
    return $?
  fi

  files=()
  dirs=()
  for arg in "${ops[@]}"; do
    if [ -d "$arg" ] && [ ! -L "$arg" ]; then
      dirs+=("$arg")
    else
      files+=("$arg")
    fi
  done

  if [ ${#files[@]} -gt 0 ]; then
    command ls ${opts[@]+"${opts[@]}"} -- ${files[@]+"${files[@]}"} || exit_code=$?
    printed=1
  fi

  if [ ${#dirs[@]} -gt 1 ] || [ ${#files[@]} -gt 0 ]; then
    header_needed=1
  fi

  for dir in "${dirs[@]}"; do
    if [ "$printed" -eq 1 ]; then
      printf '\n'
    fi
    if [ "$header_needed" -eq 1 ]; then
      printf '%s:\n' "$dir"
    fi

    names="$(mktemp)" || return 1
    if [ "$list_all" -eq 1 ] || [ "$list_almost" -eq 1 ]; then
      command ls -1A -- "$dir" >"$names" || {
        rc=$?
        command rm -f "$names"
        return "$rc"
      }
    else
      command ls -1 -- "$dir" >"$names" || {
        rc=$?
        command rm -f "$names"
        return "$rc"
      }
    fi

    entries=()
    if [ "$list_all" -eq 1 ]; then
      entries=(. ..)
    fi
    while IFS= read -r name || [ -n "$name" ]; do
      [ -n "$name" ] || continue
      entries+=("$name")
    done <"$names"
    command rm -f "$names"

    group=()
    for name in "${entries[@]}"; do
      entry_path="$dir/$name"
      [ "$dir" = / ] && entry_path="/$name"
      if [ -d "$entry_path" ] && [ ! -L "$entry_path" ]; then
        group+=("$name")
      fi
    done
    if [ ${#group[@]} -gt 0 ]; then
      (cd "$dir" && command ls ${opts[@]+"${opts[@]}"} -d -- "${group[@]}") || {
        rc=$?
        [ "$exit_code" -eq 0 ] && exit_code=$rc
      }
    fi

    group=()
    for name in "${entries[@]}"; do
      entry_path="$dir/$name"
      [ "$dir" = / ] && entry_path="/$name"
      if [ -d "$entry_path" ] && [ ! -L "$entry_path" ]; then
        continue
      fi
      group+=("$name")
    done
    if [ ${#group[@]} -gt 0 ]; then
      (cd "$dir" && command ls ${opts[@]+"${opts[@]}"} -d -- "${group[@]}") || {
        rc=$?
        [ "$exit_code" -eq 0 ] && exit_code=$rc
      }
    fi
    printed=1
  done

  return "$exit_code"
}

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

# env-sync: pull the latest env-baseline from https://e.treewidth.cc and apply it.
# Safe to run again. Reloads aliases and functions in this shell; run RESHELL
# afterwards if you want a full reload (PATH, prompt, packages).
env-sync() {
  local url="https://e.treewidth.cc"
  local dir="${ENV_BASELINE:-$HOME/.env-baseline}"
  local tmp exit_code

  if ! _has curl; then
    echo "env-sync: curl is required." >&2
    return 1
  fi

  tmp="$(mktemp)" || return 1
  echo "Syncing env-baseline from $url ..."
  if ! curl -fsSL "$url" -o "$tmp"; then
    command rm -f "$tmp"
    echo "env-sync: could not download $url" >&2
    return 1
  fi

  # Keep the installer's clone dir aligned with the baseline this shell loaded.
  exit_code=0
  ENV_BASELINE_DIR="$dir" bash "$tmp" || exit_code=$?
  command rm -f "$tmp"
  if [ "$exit_code" -ne 0 ]; then
    echo "env-sync: installer failed." >&2
    return "$exit_code"
  fi

  if [ -f "$dir/shell/aliases.sh" ] && [ -f "$dir/shell/functions.sh" ]; then
    # shellcheck disable=SC1091
    . "$dir/shell/aliases.sh"
    # shellcheck disable=SC1091
    . "$dir/shell/functions.sh"
  fi
  echo "env-sync: done. Run RESHELL (or open a new shell) to reload everything."
}
