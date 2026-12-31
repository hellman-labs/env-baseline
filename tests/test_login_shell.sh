#!/usr/bin/env bash
# Stubbed checks for the installer's login-shell change.
# Does not modify the real login shell or /etc/shells.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL="$ROOT/install.sh"
PASS=0
FAIL=0
WORKDIR=""
ORIG_LOGIN_SHELL="$(getent passwd "$(id -un)" | awk -F: '{ print $NF }')"
ORIG_ETC_SHELLS="$(cat /etc/shells)"

cleanup() {
  if [ -n "$WORKDIR" ] && [ -d "$WORKDIR" ]; then
    rm -rf "$WORKDIR"
  fi
}
trap cleanup EXIT

# Abort if a test PATH could reach the real sudo or chsh.
assert_safe_path() {
  local path="$1" cmd resolved
  for cmd in sudo chsh; do
    resolved="$(PATH="$path" command -v "$cmd" 2>/dev/null || true)"
    [ -n "$resolved" ] || continue
    case "$resolved" in
      "$STUBS"/*) ;;
      *)
        printf 'Refusing to run installer: %s resolves to %s\n' "$cmd" "$resolved" >&2
        exit 1
        ;;
    esac
  done
}

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  FAIL=$((FAIL + 1))
}

pass() {
  printf 'PASS: %s\n' "$*"
  PASS=$((PASS + 1))
}

assert_eq() {
  local got="$1" want="$2" msg="$3"
  if [ "$got" = "$want" ]; then
    pass "$msg"
  else
    fail "$msg (got '$got', want '$want')"
  fi
}

assert_contains() {
  local haystack="$1" needle="$2" msg="$3"
  case "$haystack" in
    *"$needle"*) pass "$msg" ;;
    *) fail "$msg (missing '$needle')" ;;
  esac
}

assert_not_contains() {
  local haystack="$1" needle="$2" msg="$3"
  case "$haystack" in
    *"$needle"*) fail "$msg (found '$needle')" ;;
    *) pass "$msg" ;;
  esac
}

assert_file_empty() {
  local file="$1" msg="$2"
  if [ ! -s "$file" ]; then
    pass "$msg"
  else
    fail "$msg (file not empty: $(tr '\n' ' ' <"$file"))"
  fi
}

assert_file_contains() {
  local file="$1" needle="$2" msg="$3"
  if [ -f "$file" ] && grep -qF -- "$needle" "$file"; then
    pass "$msg"
  else
    fail "$msg (missing '$needle' in $file)"
  fi
}

# Minimal PATH with core tools, without sudo/chsh/zsh/getent/dscl.
link_base_tools() {
  local dest="$1" c src
  mkdir -p "$dest"
  for c in bash sh git grep awk sed cat cp mv ln rm mkdir chmod touch mktemp \
    date uname id dirname basename readlink tr head tail wc cut sort uniq env \
    true false sleep timeout python3 tee chown stat mkfifo find ls; do
    src="$(command -v "$c" 2>/dev/null || true)"
    [ -n "$src" ] || continue
    ln -sfn "$src" "$dest/$c"
  done
}

write_stub() {
  local path="$1"
  cat >"$path"
  chmod +x "$path"
}

setup_case() {
  WORKDIR="$(mktemp -d)"
  HOME_DIR="$WORKDIR/home"
  STUBS="$WORKDIR/stubs"
  BASE="$WORKDIR/base"
  LOGS="$WORKDIR/logs"
  mkdir -p "$HOME_DIR" "$STUBS" "$LOGS"
  link_base_tools "$BASE"

  # Default login-shell lookup: bash, unless a test overrides TEST_LOGIN_SHELL.
  printf '%s\n' "${TEST_LOGIN_SHELL:-/bin/bash}" >"$LOGS/login_shell"

  write_stub "$STUBS/getent" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'getent %s\n' "$*" >>"$TEST_LOGS/getent.log"
if [ "${1:-}" = passwd ]; then
  user="${2:-}"
  shell="$(cat "$TEST_LOGS/login_shell")"
  printf '%s:x:%s:%s::%s:%s\n' "$user" "$(id -u)" "$(id -g)" "$HOME" "$shell"
  exit 0
fi
exit 1
EOF

  write_stub "$STUBS/dscl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'dscl %s\n' "$*" >>"$TEST_LOGS/dscl.log"
if [ "${1:-}" = . ] && [ "${2:-}" = -read ] && [ "${4:-}" = UserShell ]; then
  printf 'UserShell: %s\n' "$(cat "$TEST_LOGS/login_shell")"
  exit 0
fi
exit 1
EOF

  write_stub "$STUBS/chsh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'chsh %s\n' "$*" >>"$TEST_LOGS/chsh.log"
# Record whether stdin is a tty; a pipe means the installer forgot /dev/tty.
if [ -t 0 ]; then
  printf 'tty\n' >>"$TEST_LOGS/chsh.stdin"
else
  printf 'notty\n' >>"$TEST_LOGS/chsh.stdin"
fi
shell=""
user=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -s) shell="$2"; shift 2 ;;
    *) user="$1"; shift ;;
  esac
done
if [ -n "$shell" ]; then
  printf '%s\n' "$shell" >"$TEST_LOGS/login_shell"
fi
exit 0
EOF

  write_stub "$STUBS/sudo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'sudo %s\n' "$*" >>"$TEST_LOGS/sudo.log"
if [ "${TEST_SUDO_FAIL:-0}" = 1 ]; then
  exit 1
fi
# Drop leading -n / -n flags used for non-interactive attempts.
while [ "${1:-}" = -n ] || [ "${1:-}" = -E ]; do
  shift
done
if [ "${1:-}" = tee ]; then
  # Never write the real /etc/shells. Capture the appended shell path.
  cat >>"$TEST_LOGS/shells.append"
  exit 0
fi
if [ "${1:-}" = chsh ]; then
  shift
  exec chsh "$@"
fi
# Unknown sudo command: succeed without doing anything dangerous.
exit 0
EOF

  write_stub "$STUBS/zsh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

  write_stub "$STUBS/uname" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [ "${TEST_UNAME:-}" = Darwin ]; then
  if [ "${1:-}" = -s ] || [ "$#" -eq 0 ]; then
    printf 'Darwin\n'
    exit 0
  fi
fi
exec /usr/bin/uname "$@"
EOF
}

run_install() {
  local extra_path="${1:-$STUBS:$BASE}"
  local outfile="$LOGS/install.out"
  local errfile="$LOGS/install.err"
  assert_safe_path "$extra_path"
  set +e
  timeout 15 env \
    HOME="$HOME_DIR" \
    USER="$(id -un)" \
    SHELL="${TEST_SHELL_VAR:-/bin/bash}" \
    PATH="$extra_path" \
    TEST_LOGS="$LOGS" \
    TEST_SUDO_FAIL="${TEST_SUDO_FAIL:-0}" \
    TEST_UNAME="${TEST_UNAME:-}" \
    ENV_BASELINE_SKIP_PACKAGES=1 \
    ENV_BASELINE_KEEP_SHELL="${ENV_BASELINE_KEEP_SHELL:-}" \
    "$INSTALL" >"$outfile" 2>"$errfile"
  INSTALL_STATUS=$?
  set -e
  INSTALL_OUT="$(cat "$outfile")"
  INSTALL_ERR="$(cat "$errfile")"
  INSTALL_ALL="$INSTALL_OUT"$'\n'"$INSTALL_ERR"
}

run_install_piped() {
  local extra_path="${1:-$STUBS:$BASE}"
  local outfile="$LOGS/install.out"
  local errfile="$LOGS/install.err"
  assert_safe_path "$extra_path"
  set +e
  timeout 15 env \
    HOME="$HOME_DIR" \
    USER="$(id -un)" \
    SHELL="${TEST_SHELL_VAR:-/bin/bash}" \
    PATH="$extra_path" \
    TEST_LOGS="$LOGS" \
    TEST_SUDO_FAIL="${TEST_SUDO_FAIL:-0}" \
    TEST_UNAME="${TEST_UNAME:-}" \
    ENV_BASELINE_SKIP_PACKAGES=1 \
    ENV_BASELINE_KEEP_SHELL="${ENV_BASELINE_KEEP_SHELL:-}" \
    bash -c "cat \"\$1\" | bash" _ "$INSTALL" >"$outfile" 2>"$errfile"
  INSTALL_STATUS=$?
  set -e
  INSTALL_OUT="$(cat "$outfile")"
  INSTALL_ERR="$(cat "$errfile")"
  INSTALL_ALL="$INSTALL_OUT"$'\n'"$INSTALL_ERR"
}

# Piped install from a checkout would try to clone. Point it at this repo.
prepare_piped_clone() {
  git clone --quiet --depth 1 "file://$ROOT" "$HOME_DIR/.env-baseline"
}

# Run the installer with a fake /etc/shells, without touching the real file.
run_install_with_shells() {
  local shells_file="$1"
  local extra_path="${2:-$STUBS:$BASE}"
  local outfile="$LOGS/install.out"
  local errfile="$LOGS/install.err"
  local user
  user="$(id -un)"
  assert_safe_path "$extra_path"
  set +e
  timeout 20 sudo -n unshare --mount --propagation private bash -c '
    mount --bind "$1" /etc/shells
    shift
    exec runuser -u "$1" -- env "${@:2}"
  ' _ "$shells_file" "$user" \
    HOME="$HOME_DIR" \
    USER="$user" \
    SHELL="${TEST_SHELL_VAR:-/bin/bash}" \
    PATH="$extra_path" \
    TEST_LOGS="$LOGS" \
    TEST_SUDO_FAIL="${TEST_SUDO_FAIL:-0}" \
    TEST_UNAME="${TEST_UNAME:-}" \
    ENV_BASELINE_SKIP_PACKAGES=1 \
    ENV_BASELINE_KEEP_SHELL="${ENV_BASELINE_KEEP_SHELL:-}" \
    "$INSTALL" >"$outfile" 2>"$errfile"
  INSTALL_STATUS=$?
  set -e
  INSTALL_OUT="$(cat "$outfile")"
  INSTALL_ERR="$(cat "$errfile")"
  INSTALL_ALL="$INSTALL_OUT"$'\n'"$INSTALL_ERR"
}

# ---------------------------------------------------------------------------
# already zsh (Linux): getent says zsh even if $SHELL is bash. No chsh, no prompt.
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/usr/bin/zsh TEST_SHELL_VAR=/bin/bash
setup_case
run_install
assert_eq "$INSTALL_STATUS" 0 "already zsh: installer succeeds"
assert_file_empty "$LOGS/chsh.log" "already zsh: chsh is not called"
assert_file_empty "$LOGS/sudo.log" "already zsh: sudo is not used for the shell"
assert_not_contains "$INSTALL_ALL" "Password" "already zsh: no password prompt"
assert_not_contains "$INSTALL_ALL" "Optional, make zsh your login shell" "already zsh: no leftover chsh hint"
assert_contains "$INSTALL_ALL" "exec zsh" "already zsh: Next line says exec zsh"
assert_not_contains "$INSTALL_ALL" "exec \$SHELL" "already zsh: Next line does not say exec \$SHELL"
cleanup
WORKDIR=""

# ---------------------------------------------------------------------------
# already zsh on macOS (default): dscl reports /bin/zsh. No-op.
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/bin/zsh TEST_SHELL_VAR=/bin/zsh TEST_UNAME=Darwin
setup_case
run_install
assert_eq "$INSTALL_STATUS" 0 "macos already zsh: installer succeeds"
assert_file_empty "$LOGS/chsh.log" "macos already zsh: chsh is not called"
assert_file_contains "$LOGS/dscl.log" "UserShell" "macos already zsh: login shell is read with dscl"
assert_file_empty "$LOGS/sudo.log" "macos already zsh: sudo is not used"
assert_contains "$INSTALL_ALL" "exec zsh" "macos already zsh: Next line says exec zsh"
cleanup
WORKDIR=""
TEST_UNAME=""

# ---------------------------------------------------------------------------
# opt-out
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/bin/bash ENV_BASELINE_KEEP_SHELL=1
setup_case
run_install
assert_eq "$INSTALL_STATUS" 0 "opt-out: installer succeeds"
assert_contains "$INSTALL_ALL" "ENV_BASELINE_KEEP_SHELL" "opt-out: prints that the change was skipped"
assert_file_empty "$LOGS/chsh.log" "opt-out: chsh is not called"
assert_contains "$INSTALL_ALL" "exec \$SHELL" "opt-out: Next line keeps exec \$SHELL"
assert_not_contains "$INSTALL_ALL" "exec zsh" "opt-out: Next line does not say exec zsh"
cleanup
WORKDIR=""
ENV_BASELINE_KEEP_SHELL=""

# ---------------------------------------------------------------------------
# no TTY and no non-interactive sudo: skip with a one-line how-to, do not hang
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/bin/bash TEST_SUDO_FAIL=1
setup_case
# Hide working sudo by making the stub fail, matching a missing password/TTY.
run_install
assert_eq "$INSTALL_STATUS" 0 "no TTY: installer still succeeds"
assert_file_empty "$LOGS/chsh.log" "no TTY: chsh is not left waiting on a prompt"
assert_contains "$INSTALL_ALL" "chsh -s" "no TTY: skip message says how to change the shell by hand"
# One-line skip: the how-to should appear, and the rest of the install still finished.
assert_contains "$INSTALL_ALL" "env-baseline is installed" "no TTY: rest of the install completes"
assert_contains "$INSTALL_ALL" "exec \$SHELL" "no TTY: Next line keeps exec \$SHELL while login shell is still bash"
cleanup
WORKDIR=""
TEST_SUDO_FAIL=0

# Also cover sudo missing entirely, with no TTY.
TEST_LOGIN_SHELL=/bin/bash
setup_case
rm -f "$STUBS/sudo"
# PATH without sudo: stubs + base tools only (base tools do not include sudo).
run_install "$STUBS:$BASE"
assert_eq "$INSTALL_STATUS" 0 "no sudo and no TTY: installer still succeeds"
assert_contains "$INSTALL_ALL" "chsh -s" "no sudo and no TTY: skip message says how to do it by hand"
assert_contains "$INSTALL_ALL" "env-baseline is installed" "no sudo and no TTY: rest of the install completes"
cleanup
WORKDIR=""

# ---------------------------------------------------------------------------
# missing /etc/shells entry: fake zsh path is not listed, installer adds it
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/bin/bash
setup_case
FAKE_ZSH="$STUBS/zsh"
run_install
assert_eq "$INSTALL_STATUS" 0 "missing shells entry: installer succeeds"
assert_file_contains "$LOGS/shells.append" "$FAKE_ZSH" "missing shells entry: zsh path is appended"
assert_file_contains "$LOGS/chsh.log" "$FAKE_ZSH" "missing shells entry: chsh uses that zsh path"
cleanup
WORKDIR=""

# ---------------------------------------------------------------------------
# success on Linux: getent reports bash, installer sets zsh
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/bin/bash TEST_SHELL_VAR=/bin/zsh
setup_case
run_install
assert_eq "$INSTALL_STATUS" 0 "linux success: installer succeeds"
assert_file_contains "$LOGS/chsh.log" "-s" "linux success: chsh is invoked"
assert_eq "$(cat "$LOGS/login_shell")" "$STUBS/zsh" "linux success: login shell becomes zsh"
assert_contains "$INSTALL_ALL" "login shell" "linux success: summary mentions the login shell"
assert_file_contains "$LOGS/getent.log" "passwd" "linux success: used getent rather than \$SHELL"
assert_contains "$INSTALL_ALL" "exec zsh" "linux success: Next line says exec zsh after the switch"
assert_not_contains "$INSTALL_ALL" "exec \$SHELL" "linux success: Next line does not say exec \$SHELL"
cleanup
WORKDIR=""

# Second run is a no-op once the stubbed login shell is zsh.
TEST_LOGIN_SHELL=""
setup_case
printf '%s\n' "$STUBS/zsh" >"$LOGS/login_shell"
run_install
assert_eq "$INSTALL_STATUS" 0 "linux idempotent: second run succeeds"
assert_file_empty "$LOGS/chsh.log" "linux idempotent: chsh is not called again"
cleanup
WORKDIR=""

# ---------------------------------------------------------------------------
# success on macOS: dscl reports bash, installer sets zsh
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/bin/bash TEST_UNAME=Darwin TEST_SHELL_VAR=/bin/bash
setup_case
run_install
assert_eq "$INSTALL_STATUS" 0 "macos success: installer succeeds"
assert_file_contains "$LOGS/dscl.log" "UserShell" "macos success: login shell is read with dscl"
assert_file_contains "$LOGS/chsh.log" "-s" "macos success: chsh is invoked"
assert_file_empty "$LOGS/getent.log" "macos success: did not use getent"
assert_eq "$(cat "$LOGS/login_shell")" "$STUBS/zsh" "macos success: login shell becomes zsh"
assert_contains "$INSTALL_ALL" "exec zsh" "macos success: Next line says exec zsh after the switch"
cleanup
WORKDIR=""
TEST_UNAME=""

# ---------------------------------------------------------------------------
# zsh already listed in /etc/shells: do not append it again
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/bin/bash
setup_case
printf '%s\n' "$STUBS/zsh" >"$WORKDIR/shells"
run_install_with_shells "$WORKDIR/shells"
assert_eq "$INSTALL_STATUS" 0 "listed shells entry: installer succeeds"
assert_file_empty "$LOGS/shells.append" "listed shells entry: /etc/shells is left unchanged"
assert_file_contains "$LOGS/chsh.log" "$STUBS/zsh" "listed shells entry: chsh still runs"
cleanup
WORKDIR=""

# ---------------------------------------------------------------------------
# TTY fallback: no sudo, but a usable tty, so chsh can prompt there
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/bin/bash
setup_case
rm -f "$STUBS/sudo"
printf '%s\n' "$STUBS/zsh" >"$WORKDIR/shells"
assert_safe_path "$STUBS:$BASE"
set +e
timeout 20 sudo -n unshare --mount --propagation private bash -c '
  mount --bind "$1" /etc/shells
  shift
  exec runuser -u "$1" -- /usr/bin/script -q -c "$2" /dev/null
' _ "$WORKDIR/shells" "$(id -un)" \
  "env HOME='$HOME_DIR' USER='$(id -un)' SHELL=/bin/bash PATH='$STUBS:$BASE' TEST_LOGS='$LOGS' ENV_BASELINE_SKIP_PACKAGES=1 '$INSTALL'" \
  >"$LOGS/install.out" 2>"$LOGS/install.err"
INSTALL_STATUS=$?
set -e
INSTALL_ALL="$(cat "$LOGS/install.out")"$'\n'"$(cat "$LOGS/install.err")"
assert_eq "$INSTALL_STATUS" 0 "tty fallback: installer succeeds"
assert_file_contains "$LOGS/chsh.log" "-s" "tty fallback: chsh is invoked"
assert_file_contains "$LOGS/chsh.stdin" "tty" "tty fallback: chsh stdin is the tty, not the pipe"
cleanup
WORKDIR=""

# ---------------------------------------------------------------------------
# curl | bash: stdin is a pipe; installer must not hang, and can still set zsh
# when sudo works non-interactively.
# ---------------------------------------------------------------------------
TEST_LOGIN_SHELL=/bin/bash
setup_case
prepare_piped_clone
run_install_piped
assert_eq "$INSTALL_STATUS" 0 "curl pipe: installer succeeds without hanging"
assert_eq "$(cat "$LOGS/login_shell")" "$STUBS/zsh" "curl pipe: login shell becomes zsh"
cleanup
WORKDIR=""

# The suite must not have changed the real account or /etc/shells.
assert_eq "$(getent passwd "$(id -un)" | awk -F: '{ print $NF }')" "$ORIG_LOGIN_SHELL" "real login shell is unchanged"
assert_eq "$(cat /etc/shells)" "$ORIG_ETC_SHELLS" "real /etc/shells is unchanged"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
