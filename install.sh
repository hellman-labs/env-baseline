#!/usr/bin/env bash
# env-baseline installer. Safe to run again: it only adds what is missing.
#
#   curl -fsSL https://e.treewidth.cc | bash
#
# Options (environment variables):
#   ENV_BASELINE_DIR=<path>       where to clone the repo (default: ~/.env-baseline)
#   ENV_BASELINE_REPO=<git url>   override REPO_URL below
#   ENV_BASELINE_BRANCH=<name>    branch to clone (default: main)
#   ENV_BASELINE_SKIP_PACKAGES=1  do not install packages, only link dotfiles
set -euo pipefail

REPO_URL="${ENV_BASELINE_REPO:-https://github.com/hellman-labs/env-baseline.git}"
REPO_BRANCH="${ENV_BASELINE_BRANCH:-main}"
INSTALL_DIR="${ENV_BASELINE_DIR:-$HOME/.env-baseline}"
SKIP_PACKAGES="${ENV_BASELINE_SKIP_PACKAGES:-0}"

# Core CLI tools. Debian/Ubuntu package names differ from Homebrew names.
APT_PACKAGES=(
  git curl ca-certificates unzip zsh less lsof iproute2 python3
  bat fd-find fzf ripgrep jq neovim tree wget ncdu gdu
  hyperfine shfmt dos2unix nmap wakeonlan gh
)
BREW_PACKAGES=(
  git bat fd fzf ripgrep jq neovim tree wget ncdu gdu
  hyperfine shfmt dos2unix nmap wakeonlan gh fnm coreutils
)

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
MARKER="# env-baseline"
SUMMARY=()

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
did()  { SUMMARY+=("$*"); }
has()  { command -v "$1" >/dev/null 2>&1; }

# Move $1 to $1.bak-<timestamp>.
backup() {
  mv "$1" "$1.bak-$TIMESTAMP"
  did "Backed up $1 -> $1.bak-$TIMESTAMP"
}

# Symlink $2 -> $1. Back up whatever is at $2 first.
link_file() {
  local src="$1" dst="$2"
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    return 0
  fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    backup "$dst"
  fi
  mkdir -p "$(dirname "$dst")"
  ln -s "$src" "$dst"
  did "Linked $dst -> $src"
}

# The whole script runs inside main(), so bash reads all of it before it starts.
# This keeps "curl | bash" safe if a command reads from stdin.
main() {

# ---------------------------------------------------------------------------
# 1. Checks and OS detection
# ---------------------------------------------------------------------------

[ "$(id -u)" -ne 0 ] || die "Do not run as root. Run as your normal user; sudo is used only for packages."

OS=""
case "$(uname -s)" in
  Darwin) OS=macos ;;
  Linux)
    if [ -r /etc/os-release ]; then
      # shellcheck disable=SC1091
      . /etc/os-release
      case " ${ID:-} ${ID_LIKE:-} " in
        *" debian "* | *" ubuntu "*) OS=debian ;;
      esac
    fi
    ;;
esac
if [ -z "$OS" ]; then
  warn "Unsupported OS. Skipping packages; dotfiles will still be linked."
  SKIP_PACKAGES=1
fi
say "OS: ${OS:-unknown}"

# Fail early, before any package is installed, if there is nothing to clone.
# (Not needed when run from a checkout, or when an existing clone is present.)
if [ -z "$REPO_URL" ] && ! { [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "$(dirname "${BASH_SOURCE[0]}")/shell/init.sh" ]; } && [ ! -d "$INSTALL_DIR/.git" ]; then
  die "REPO_URL is empty. Set it in install.sh or pass ENV_BASELINE_REPO=<git url>."
fi

# ---------------------------------------------------------------------------
# 2. Packages
# ---------------------------------------------------------------------------

install_apt() {
  has sudo || die "sudo not found. Install it, or set ENV_BASELINE_SKIP_PACKAGES=1."
  local missing=() available=() skipped=() p
  for p in "${APT_PACKAGES[@]}"; do
    dpkg -s "$p" >/dev/null 2>&1 || missing+=("$p")
  done
  if [ ${#missing[@]} -eq 0 ]; then
    return 0
  fi

  say "Installing with apt: ${missing[*]}"
  sudo apt-get update -qq
  # Older releases lack some packages. Install what exists, report the rest.
  for p in "${missing[@]}"; do
    if apt-cache show "$p" >/dev/null 2>&1; then
      available+=("$p")
    else
      skipped+=("$p")
    fi
  done
  if [ ${#available[@]} -gt 0 ]; then
    sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${available[@]}"
    did "apt installed: ${available[*]}"
  fi

  # gh is not in the repos of older releases. Use GitHub's official apt repo.
  if ! has gh; then
    say "Adding the GitHub CLI apt repository"
    sudo mkdir -p -m 755 /etc/apt/keyrings
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg |
      sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
    sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" |
      sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
    sudo apt-get update -qq
    sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq gh
    did "apt installed: gh (from cli.github.com)"
  fi

  local rest=()
  for p in ${skipped[@]+"${skipped[@]}"}; do
    [ "$p" = gh ] || rest+=("$p")
  done
  [ ${#rest[@]} -eq 0 ] || did "Not available in apt on this release (skipped): ${rest[*]}"
}

install_fnm_linux() {
  local dir="${XDG_DATA_HOME:-$HOME/.local/share}/fnm"
  if has fnm || [ -x "$dir/fnm" ]; then
    return 0
  fi
  say "Installing fnm to $dir"
  curl -fsSL https://fnm.vercel.app/install | bash -s -- --install-dir "$dir" --skip-shell
  did "Installed fnm"
}

install_brew() {
  if ! has brew; then
    for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
      [ -x "$b" ] && eval "$("$b" shellenv)" && break
    done
  fi
  if ! has brew; then
    say "Installing Homebrew"
    NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
      [ -x "$b" ] && eval "$("$b" shellenv)" && break
    done
    did "Installed Homebrew"
  fi
  local missing=() p
  for p in "${BREW_PACKAGES[@]}"; do
    brew list --formula "$p" >/dev/null 2>&1 || missing+=("$p")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    say "Installing with brew: ${missing[*]}"
    brew install "${missing[@]}"
    did "brew installed: ${missing[*]}"
  fi
}

install_node() {
  local fnm_bin
  fnm_bin="$(command -v fnm || echo "${XDG_DATA_HOME:-$HOME/.local/share}/fnm/fnm")"
  [ -x "$fnm_bin" ] || return 0
  # Install the Node LTS only if fnm manages no Node version yet.
  if ! "$fnm_bin" list 2>/dev/null | grep -q 'v[0-9]'; then
    say "Installing Node LTS with fnm"
    "$fnm_bin" install --lts
    did "Installed Node LTS (fnm)"
  fi
}

install_oh_my_zsh() {
  local zsh_dir="${ZSH:-$HOME/.oh-my-zsh}"
  if [ ! -d "$zsh_dir" ]; then
    # Clone instead of the official installer, so it does not rewrite ~/.zshrc.
    git clone --quiet --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$zsh_dir"
    did "Installed Oh My Zsh to $zsh_dir"
  fi
  local plugins="${ZSH_CUSTOM:-$zsh_dir/custom}/plugins" name
  for name in zsh-autosuggestions zsh-syntax-highlighting; do
    if [ ! -d "$plugins/$name" ]; then
      git clone --quiet --depth 1 "https://github.com/zsh-users/$name.git" "$plugins/$name"
      did "Installed zsh plugin $name"
    fi
  done
}

if [ "$SKIP_PACKAGES" != 1 ]; then
  case "$OS" in
    debian) install_apt; install_fnm_linux ;;
    macos) install_brew ;;
  esac
  install_node
else
  say "Skipping packages"
fi
has git || die "git is required. Install it, then run this script again."

# ---------------------------------------------------------------------------
# 3. Get the repo
# ---------------------------------------------------------------------------

# Run from a checkout: use it. Run through curl | bash: clone or update.
SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "$(dirname "${BASH_SOURCE[0]}")/shell/init.sh" ]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

if [ -n "$SCRIPT_DIR" ]; then
  BASELINE_DIR="$SCRIPT_DIR"
  say "Using local checkout: $BASELINE_DIR"
elif [ -d "$INSTALL_DIR/.git" ]; then
  BASELINE_DIR="$INSTALL_DIR"
  say "Updating $BASELINE_DIR"
  if git -C "$BASELINE_DIR" pull --quiet --ff-only; then
    did "Updated $BASELINE_DIR"
  else
    warn "Could not fast-forward $BASELINE_DIR (local changes?). Using it as it is."
  fi
elif [ -e "$INSTALL_DIR" ]; then
  die "$INSTALL_DIR exists but is not a git checkout. Move it away or set ENV_BASELINE_DIR."
else
  git clone --quiet --depth 1 --branch "$REPO_BRANCH" "$REPO_URL" "$INSTALL_DIR"
  BASELINE_DIR="$INSTALL_DIR"
  did "Cloned $REPO_URL -> $BASELINE_DIR"
fi

# zsh plugins need git, so they come after the package step.
# ENV_BASELINE_SKIP_PACKAGES=1 skips these clones too.
if [ "$SKIP_PACKAGES" != 1 ] && has zsh; then
  install_oh_my_zsh
fi

# ---------------------------------------------------------------------------
# 4. Dotfiles
# ---------------------------------------------------------------------------

# Personal values. Never tracked by git.
if [ ! -f "$HOME/.env.local" ]; then
  cp "$BASELINE_DIR/env.local.example" "$HOME/.env.local"
  chmod 600 "$HOME/.env.local"
  did "Created ~/.env.local from env.local.example (fill it in)"
fi

# Global gitignore: git reads ~/.config/git/ignore when core.excludesfile is not set.
link_file "$BASELINE_DIR/git/ignore" "${XDG_CONFIG_HOME:-$HOME/.config}/git/ignore"
if excludes="$(git config --file "$HOME/.gitconfig" core.excludesfile 2>/dev/null)"; then
  warn "~/.gitconfig sets core.excludesfile=$excludes, so git/ignore is not used. Remove that line to use it."
fi

# Shared git settings through [include]. Always write to ~/.gitconfig with --file,
# so nothing personal ends up in a tracked file.
touch "$HOME/.gitconfig"
GITCONFIG_INCLUDE="$BASELINE_DIR/git/gitconfig"
case "$GITCONFIG_INCLUDE" in "$HOME"/*) GITCONFIG_INCLUDE="~/${GITCONFIG_INCLUDE#"$HOME"/}" ;; esac
if ! git config --file "$HOME/.gitconfig" --get-all include.path 2>/dev/null | grep -qxF "$GITCONFIG_INCLUDE"; then
  cp -p "$HOME/.gitconfig" "$HOME/.gitconfig.bak-$TIMESTAMP"
  git config --file "$HOME/.gitconfig" --add include.path "$GITCONFIG_INCLUDE"
  did "Added [include] path = $GITCONFIG_INCLUDE to ~/.gitconfig (backup: ~/.gitconfig.bak-$TIMESTAMP)"
fi

# Git identity from ~/.env.local, only where ~/.gitconfig has no value yet.
GIT_USER_NAME="" GIT_USER_EMAIL="" GIT_SIGNING_KEY=""
# shellcheck disable=SC1091
. "$HOME/.env.local"
set_git_if_empty() {
  local key="$1" value="$2"
  [ -n "$value" ] || return 0
  git config --file "$HOME/.gitconfig" "$key" >/dev/null 2>&1 && return 0
  git config --file "$HOME/.gitconfig" "$key" "$value"
  did "Set git $key"
}
set_git_if_empty user.name "$GIT_USER_NAME"
set_git_if_empty user.email "$GIT_USER_EMAIL"
set_git_if_empty user.signingkey "$GIT_SIGNING_KEY"
[ -z "$GIT_SIGNING_KEY" ] || set_git_if_empty commit.gpgsign true
git config --file "$HOME/.gitconfig" user.email >/dev/null 2>&1 ||
  warn "No git identity yet. Fill in GIT_USER_NAME and GIT_USER_EMAIL in ~/.env.local, then run this script again."

# One line in each shell rc file loads the baseline.
RC_DIR="$BASELINE_DIR"
case "$RC_DIR" in "$HOME"/*) RC_DIR="\$HOME/${RC_DIR#"$HOME"/}" ;; esac
RC_LINE="export ENV_BASELINE=\"$RC_DIR\"; [ -f \"\$ENV_BASELINE/shell/init.sh\" ] && . \"\$ENV_BASELINE/shell/init.sh\"  $MARKER"

for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
  [ -f "$rc" ] || touch "$rc"
  if grep -qxF "$RC_LINE" "$rc"; then
    continue
  fi
  cp -p "$rc" "$rc.bak-$TIMESTAMP"
  # Drop an old env-baseline line (for example a different path), then append the current one.
  # Write into the file (not mv), so a symlinked rc file stays a symlink.
  tmp="$(mktemp)"
  grep -vF "$MARKER" "$rc" >"$tmp" || true
  printf '%s\n' "$RC_LINE" >>"$tmp"
  cat "$tmp" >"$rc"
  rm -f "$tmp"
  did "Added source line to $rc (backup: $rc.bak-$TIMESTAMP)"
done

# ---------------------------------------------------------------------------
# 5. Summary
# ---------------------------------------------------------------------------

echo
say "env-baseline is installed in $BASELINE_DIR"
if [ ${#SUMMARY[@]} -eq 0 ]; then
  echo "  Nothing to do. Everything was already in place."
else
  for line in "${SUMMARY[@]}"; do
    echo "  - $line"
  done
fi
echo
echo "Next:"
echo "  - Open a new shell (or run: exec \$SHELL) to load the baseline"
echo "  - Fill in ~/.env.local"
echo "  - Later updates: run env-sync  (pulls the latest from https://e.treewidth.cc)"
if has zsh && [ "$(basename "${SHELL:-}")" != zsh ]; then
  echo "  - Optional, make zsh your login shell: chsh -s \"$(command -v zsh)\""
fi
}

main "$@"
