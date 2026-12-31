# env-baseline

My shell baseline for a fresh machine: aliases, functions, prompt, git settings and core CLI tools. Works in bash and zsh, on Ubuntu/Debian, Arch Linux (including Omarchy) and macOS.

## Install

```sh
curl -fsSL https://e.treewidth.cc | bash
```

Then open a new shell (or run `exec $SHELL`) and fill in `~/.env.local`.

To pull later updates from the same URL: `env-sync`. It re-runs the installer (safe to run again), reloads aliases and functions in the current shell, and tells you to run `RESHELL` for a full reload.

From a local checkout: `./install.sh`. To link the dotfiles without installing packages: `ENV_BASELINE_SKIP_PACKAGES=1 ./install.sh`. To leave your login shell unchanged: `ENV_BASELINE_KEEP_SHELL=1 ./install.sh`.

## What it changes

The installer is safe to run again. It never needs root; it uses `sudo` only for `apt` and `pacman` (and AUR helpers use it for packages), and to add zsh to `/etc/shells` or set the login shell when that needs root. Before it changes a file, it saves a copy as `<file>.bak-<timestamp>`.

| Target | Change |
| --- | --- |
| Packages | Installs missing core tools with `apt` (Debian/Ubuntu), `pacman` (Arch/Omarchy) or `brew` (macOS), plus Node LTS with `fnm` or `mise`. See `APT_PACKAGES`, `ARCH_PACKAGES` and `BREW_PACKAGES` in `install.sh`. |
| `~/.env-baseline` | Clones this repo (or pulls if it is there). Skipped when run from a checkout. |
| `~/.oh-my-zsh` | Clones Oh My Zsh and two plugins, if zsh is installed and they are missing. Skipped with `ENV_BASELINE_SKIP_PACKAGES=1`. |
| `~/.bashrc`, `~/.zshrc` | Appends one line, marked `# env-baseline`, that sources `shell/init.sh`. |
| `~/.gitconfig` | Adds `[include] path = ~/.env-baseline/git/gitconfig`. Sets `user.*` from `~/.env.local` only if not set yet. |
| `~/.config/git/ignore` | Symlink to `git/ignore` (global gitignore). |
| `~/.env.local` | Created from `env.local.example` if missing (mode 600). Never tracked. |
| Login shell | If zsh is installed and is not already your login shell, sets zsh as the login shell. Adds the zsh path to `/etc/shells` first when it is missing. Skipped with `ENV_BASELINE_KEEP_SHELL=1`. |

It does not touch `~/.ssh` or push anything.

The login shell is read from the account database (`getent passwd` on Linux, `dscl` on macOS), not from `$SHELL`. The change is a no-op when the login shell is already zsh, including on macOS where zsh is the default. Under `curl | bash`, stdin is the download pipe, so the installer uses `sudo chsh` when `sudo` is available, or `chsh` on `/dev/tty` otherwise. If there is no usable TTY and no non-interactive way to change the shell, it skips that step, prints how to run `chsh` by hand, and continues. Open a new terminal (or log out and back in) after a successful change.

## Arch Linux and Omarchy

On Arch and Arch-based systems such as Omarchy 4.x, the installer adds only the missing packages with `sudo pacman -S --needed --noconfirm`. Omarchy already includes many of these tools. Arch names some packages differently: `fd` (Debian: `fd-find`) and `github-cli` (Debian/Homebrew: `gh`).

The installer does not sync package databases or upgrade the system. If pacman cannot find or download packages, update the system first (`omarchy update` on Omarchy, `sudo pacman -Syu` on Arch) and run the installer again.

All default packages are in the official Arch repos. If a package is not available there, or is listed in `ARCH_AUR_PACKAGES`, the installer uses `yay` or `paru`. Without either helper, it skips that package and prints a note.

When `mise` is present, as on Omarchy, the installer skips `fnm` and installs Node with `mise use -g node@lts`, unless mise already has a global Node version. On Arch without mise, it uses `fnm` as on Debian/Ubuntu.

The `# env-baseline` line is appended to `~/.bashrc`, after Omarchy's own setup. Its existing contents are preserved, and a backup is saved. The installer does not change `~/.config/hypr` or `/usr/share/omarchy`.

## Layout

```
install.sh          installer (REPO_URL at the top)
env.local.example   placeholders for personal values -> ~/.env.local
shell/init.sh       entry point; loads the files below
shell/env.sh        PATH, EDITOR, pager, tool env
shell/aliases.sh    aliases (bash + zsh); `ls` / `l` / `ll` show folders before files
shell/functions.sh  functions (bash + zsh), including `RESHELL` (reload your shell, same as `exec $SHELL`) and `env-sync` (pull the latest baseline from https://e.treewidth.cc)
shell/zsh.zsh       Oh My Zsh, plugins, vi mode (zsh only)
shell/bash.bash     prompt, history, vi mode (bash only)
shell/shellfun.zsh  `shellfun` helper for personal functions (zsh only)
git/gitconfig       shared git settings
git/ignore          global gitignore
ssh/config.example  SSH defaults to copy by hand
```

## Uninstall

Delete the `# env-baseline` line from `~/.bashrc` and `~/.zshrc`, the `include.path` entry from `~/.gitconfig`, the `~/.config/git/ignore` symlink, and `~/.env-baseline`. If the installer changed your login shell, switch it back with `chsh` if you want.
