# env-baseline

My shell baseline for a fresh machine: aliases, functions, prompt, git settings and core CLI tools. Works in bash and zsh, on Ubuntu/Debian and macOS.

## Install

```sh
curl -fsSL https://e.treewidth.cc | bash
```

Then open a new shell (or run `exec $SHELL`) and fill in `~/.env.local`.

To pull later updates from the same URL: `env-sync`. It re-runs the installer (safe to run again), reloads aliases and functions in the current shell, and tells you to run `RESHELL` for a full reload.

From a local checkout: `./install.sh`. To link the dotfiles without installing packages: `ENV_BASELINE_SKIP_PACKAGES=1 ./install.sh`.

## What it changes

The installer is safe to run again. It never needs root; it uses `sudo` only for `apt`. Before it changes a file, it saves a copy as `<file>.bak-<timestamp>`.

| Target | Change |
| --- | --- |
| Packages | Installs missing core tools with `apt` (Debian/Ubuntu) or `brew` (macOS), plus `fnm` and Node LTS. See `APT_PACKAGES` / `BREW_PACKAGES` in `install.sh`. |
| `~/.env-baseline` | Clones this repo (or pulls if it is there). Skipped when run from a checkout. |
| `~/.oh-my-zsh` | Clones Oh My Zsh and two plugins, if zsh is installed and they are missing. Skipped with `ENV_BASELINE_SKIP_PACKAGES=1`. |
| `~/.bashrc`, `~/.zshrc` | Appends one line, marked `# env-baseline`, that sources `shell/init.sh`. |
| `~/.gitconfig` | Adds `[include] path = ~/.env-baseline/git/gitconfig`. Sets `user.*` from `~/.env.local` only if not set yet. |
| `~/.config/git/ignore` | Symlink to `git/ignore` (global gitignore). |
| `~/.env.local` | Created from `env.local.example` if missing (mode 600). Never tracked. |

It does not touch `~/.ssh`, change your login shell, or push anything.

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

Delete the `# env-baseline` line from `~/.bashrc` and `~/.zshrc`, the `include.path` entry from `~/.gitconfig`, the `~/.config/git/ignore` symlink, and `~/.env-baseline`.
