# shellfun: add, list, edit and remove custom shell functions.
# Each function is kept in its own file: ~/.shellfun/<name>.zsh
# Sourced by shell/init.sh (zsh only).

SHELLFUN_DIR="$HOME/.shellfun"

shellfun() {
  case "$1" in
    "")          _shellfun_add ;;
    list|ls)     _shellfun_list ;;
    edit)        _shellfun_edit "$2" ;;
    remove|rm)   _shellfun_remove "$2" ;;
    help|-h|--help) _shellfun_usage ;;
    *)           _shellfun_usage >&2; return 1 ;;
  esac
}

_shellfun_usage() {
  cat <<'EOF'
Usage:
  shellfun               Add a new function (opens vim; paste it, then :wq)
  shellfun list          Show all custom functions
  shellfun edit <name>   Edit a function
  shellfun remove <name> Remove a function
EOF
}

# Print the name of the first function defined in file $1.
# Supports both "name() {" and "function name {" styles.
_shellfun_name() {
  sed -nE \
    -e 's/^[[:space:]]*function[[:space:]]+([A-Za-z_][A-Za-z0-9_-]*).*/\1/p' \
    -e 's/^[[:space:]]*([A-Za-z_][A-Za-z0-9_-]*)[[:space:]]*\(\).*/\1/p' \
    "$1" | head -n 1
}

_shellfun_valid_name() {
  [[ "$1" =~ '^[A-Za-z_][A-Za-z0-9_-]*$' ]]
}

# Check that file $1 holds a valid function.
# On success, sets REPLY to the function name. On failure, prints the error.
_shellfun_check() {
  local file="$1" name err
  name=$(_shellfun_name "$file")
  if [[ -z "$name" ]]; then
    print -u2 -r -- "No function definition found. Use 'name() { ... }' or 'function name { ... }'."
    return 1
  fi
  if ! err=$(zsh -n "$file" 2>&1); then
    print -u2 -r -- "Syntax error:"$'\n'"$err"
    return 1
  fi
  REPLY="$name"
}

# Open file $1 in vim until it holds a valid function, or the user gives up.
# On success, sets REPLY to the function name and returns 0.
_shellfun_vim_loop() {
  local file="$1"
  while true; do
    vim "$file"
    if ! grep -q '[^[:space:]]' "$file" 2>/dev/null; then
      echo "Empty file. Nothing saved."
      return 1
    fi
    _shellfun_check "$file" && return 0
    if ! read -q "?Open vim again? [y/N] "; then
      echo; echo "Nothing saved."
      return 1
    fi
    echo
  done
}

# Ask before overwriting an existing function file. Returns 0 to continue.
_shellfun_confirm_overwrite() {
  [[ ! -e "$SHELLFUN_DIR/$1.zsh" ]] && return 0
  if read -q "?Function '$1' already exists. Overwrite? [y/N] "; then
    echo; return 0
  fi
  echo; echo "Nothing saved."
  return 1
}

# Arrow-key menu. Args are the options; the first one is the default.
# Up/Down (or k/j) moves, Enter selects, Esc or q cancels.
# On select, sets REPLY to the 1-based index and returns 0.
_shellfun_menu() {
  local -a opts=("$@")
  local sel=1 key i
  tput civis  # hide cursor
  {
    while true; do
      for i in {1..$#opts}; do
        # \e[2K clears the line, so redraws leave no leftovers
        if (( i == sel )); then
          printf '\e[2K  \e[36m❯ %s\e[0m\n' "${opts[i]}"
        else
          printf '\e[2K    %s\n' "${opts[i]}"
        fi
      done
      read -sk1 key
      case "$key" in
        $'\n'|$'\r') REPLY=$sel; return 0 ;;
        k) (( sel = sel > 1 ? sel - 1 : $#opts )) ;;
        j) (( sel = sel < $#opts ? sel + 1 : 1 )) ;;
        q) return 1 ;;
        $'\e')
          # Arrow keys send ESC [ A/B. A lone ESC means cancel.
          read -sk2 -t 0.05 key || return 1
          case "$key" in
            '[A'|'OA') (( sel = sel > 1 ? sel - 1 : $#opts )) ;;
            '[B'|'OB') (( sel = sel < $#opts ? sel + 1 : 1 )) ;;
          esac
          ;;
      esac
      printf '\e[%dA' $#opts  # move cursor back up to redraw
    done
  } always {
    tput cnorm  # show cursor again, also on Ctrl-C
  }
}

_shellfun_add() {
  echo "How do you want to make the new function?"
  if ! _shellfun_menu "Describe it and let Claude make it" "Open vim and paste it myself"; then
    echo "Cancelled."
    return 1
  fi
  if (( REPLY == 1 )); then
    _shellfun_add_claude
  else
    _shellfun_add_vim
  fi
}

# Copy a checked function file into SHELLFUN_DIR and load it.
_shellfun_save() {
  local file="$1" name="$2"
  _shellfun_confirm_overwrite "$name" || return 1
  mkdir -p "$SHELLFUN_DIR"
  cp "$file" "$SHELLFUN_DIR/$name.zsh"
  source "$SHELLFUN_DIR/$name.zsh"
  echo "Saved '$name'. You can use it now."
}

_shellfun_add_vim() {
  local tmpdir
  tmpdir=$(mktemp -d) || return 1
  {
    # .zsh suffix gives vim syntax highlighting
    _shellfun_vim_loop "$tmpdir/new.zsh" && _shellfun_save "$tmpdir/new.zsh" "$REPLY"
  } always {
    rm -rf "$tmpdir"
  }
}

_shellfun_has_claude() {
  command -v claude >/dev/null && return 0
  echo "The 'claude' command was not found. Install Claude Code, or pick the vim option." >&2
  return 1
}

# Read one line from the user into REPLY. Returns 1 if it is empty.
_shellfun_ask() {
  local text=""
  vared -p "$1" text
  if [[ -z "${text//[[:space:]]/}" ]]; then
    echo "No description. Nothing saved."
    return 1
  fi
  REPLY="$text"
}

# Rules for Claude that are the same for new and changed functions
_SHELLFUN_CLAUDE_RULES="- The function is in the file ./new.zsh (in the current directory). Write nothing else to disk.
- The file is sourced by zsh on every shell start, so it must only define functions. No other top-level code.
- Define the main function first, in the form 'name() { ... }'. Its name is how the user calls it.
- If you need helper functions, define them after the main function and prefix them with '_<name>_'.
- Check the syntax with 'zsh -n new.zsh' and fix all errors.
- Do not run the function itself.
- Make it robust: quote variables, handle missing arguments with a short usage message, and return a non-zero exit code on errors.
- Keep a short comment at the top that says what the function does and how to call it."

# Run Claude Code without interaction in directory $1 with prompt $2.
# Claude edits $1/new.zsh. Prints Claude's summary to stdout.
_shellfun_claude_run() {
  echo "Claude is working on it. This can take a minute..." >&2
  # Run in the temp dir so Claude can only write there. Tools that are
  # not allowed are denied automatically in --print mode.
  (cd "$1" && claude -p "$2" \
    --permission-mode acceptEdits \
    --allowedTools "Read" "Write" "Edit" "WebSearch" "WebFetch" \
      "Bash(zsh -n *)" "Bash(command -v *)" "Bash(type *)" "Bash(which *)" "Bash(man *)" \
    --no-session-persistence)
}

# Check Claude's result in file $1. If it has a problem, offer vim to fix it.
# On success, sets REPLY to the function name.
_shellfun_claude_check() {
  _shellfun_check "$1" && return 0
  if read -q "?Claude's function has a problem. Fix it in vim? [y/N] "; then
    echo
    _shellfun_vim_loop "$1"
  else
    echo; echo "Nothing saved."
    return 1
  fi
}

_shellfun_add_claude() {
  _shellfun_has_claude || return 1
  _shellfun_ask "What should the function do? " || return 1
  local desc="$REPLY" tmpdir summary existing
  existing=$(_shellfun_list_names | paste -sd ' ' -)
  tmpdir=$(mktemp -d) || return 1
  {
    local file="$tmpdir/new.zsh"
    local prompt="Write a new shell function for this request from the user:

$desc

Rules:
$_SHELLFUN_CLAUDE_RULES
- Create ./new.zsh. Pick a short, clear name for the function.
- Do not pick a name that hides an existing command or one of the user's custom functions: ${existing:-none}. Use 'command -v <name>' to check.

When done, reply with a concise plain-text summary for the user (no markdown headings, no code fences):
1. The function name and how to call it, with one or two examples.
2. What it does, in one or two sentences.
3. Only if needed: anything the user should know, such as tools it depends on that may not be installed, assumptions you made, or limits."

    summary=$(_shellfun_claude_run "$tmpdir" "$prompt")
    if (( $? != 0 )) || [[ ! -s "$file" ]]; then
      echo "Claude did not make the function." >&2
      [[ -n "$summary" ]] && print -r -- "$summary" >&2
      return 1
    fi
    _shellfun_claude_check "$file" || return 1
    _shellfun_save "$file" "$REPLY" || return 1
    echo
    print -r -- "$summary"
  } always {
    rm -rf "$tmpdir"
  }
}

_shellfun_list_names() {
  local names=("$SHELLFUN_DIR"/*.zsh(N:t:r))
  (( ${#names} )) && print -l -- $names
}

_shellfun_list() {
  local names
  names=$(_shellfun_list_names)
  if [[ -z "$names" ]]; then
    echo "No custom functions yet. Run 'shellfun' to add one."
    return 0
  fi
  print -r -- "$names"
}

# Check that $1 names an existing function file.
_shellfun_require() {
  if [[ -z "$1" ]]; then
    _shellfun_usage >&2; return 1
  fi
  if ! _shellfun_valid_name "$1" || [[ ! -f "$SHELLFUN_DIR/$1.zsh" ]]; then
    echo "No custom function named '$1'. Run 'shellfun list' to see them." >&2
    return 1
  fi
}

_shellfun_edit() {
  local name="$1"
  _shellfun_require "$name" || return 1
  echo "How do you want to change '$name'?"
  if ! _shellfun_menu "Describe the change and let Claude do it" "Open vim and edit it myself"; then
    echo "Cancelled."
    return 1
  fi
  if (( REPLY == 1 )); then
    _shellfun_edit_claude "$name"
  else
    _shellfun_edit_vim "$name"
  fi
}

# Save the changed file $1 for function $2, now named $3, and load it.
_shellfun_save_edit() {
  local file="$1" old="$2" new="$3"
  if [[ "$new" != "$old" ]]; then
    _shellfun_confirm_overwrite "$new" || return 1
  fi
  cp "$file" "$SHELLFUN_DIR/$new.zsh"
  if [[ "$new" != "$old" ]]; then
    # Function was renamed: drop the old one
    rm -f "$SHELLFUN_DIR/$old.zsh"
    unfunction "$old" 2>/dev/null
    echo "Renamed '$old' to '$new'."
  fi
  source "$SHELLFUN_DIR/$new.zsh"
  echo "Saved '$new'."
}

_shellfun_edit_vim() {
  local name="$1" tmpdir
  # Edit a copy, so a bad edit never breaks the saved function
  tmpdir=$(mktemp -d) || return 1
  {
    cp "$SHELLFUN_DIR/$name.zsh" "$tmpdir/$name.zsh"
    _shellfun_vim_loop "$tmpdir/$name.zsh" &&
      _shellfun_save_edit "$tmpdir/$name.zsh" "$name" "$REPLY"
  } always {
    rm -rf "$tmpdir"
  }
}

_shellfun_edit_claude() {
  local name="$1"
  _shellfun_has_claude || return 1
  _shellfun_ask "What should change? " || return 1
  local desc="$REPLY" tmpdir summary
  tmpdir=$(mktemp -d) || return 1
  {
    # Claude changes a copy, so a bad result never breaks the saved function
    local file="$tmpdir/new.zsh"
    cp "$SHELLFUN_DIR/$name.zsh" "$file"
    local prompt="Change the shell function '$name' in ./new.zsh as the user requests:

$desc

Rules:
$_SHELLFUN_CLAUDE_RULES
- Edit ./new.zsh in place. Keep the name '$name' unless the user asks for a new name.
- Change only what the request needs. Keep the rest as it is.

When done, reply with a concise plain-text summary for the user (no markdown headings, no code fences):
1. What you changed, in one or two sentences, and how to call the function now if that changed.
2. Only if needed: anything the user should know, such as tools it depends on that may not be installed, assumptions you made, or limits."

    summary=$(_shellfun_claude_run "$tmpdir" "$prompt")
    if (( $? != 0 )) || [[ ! -s "$file" ]]; then
      echo "Claude did not change the function." >&2
      [[ -n "$summary" ]] && print -r -- "$summary" >&2
      return 1
    fi
    if cmp -s "$file" "$SHELLFUN_DIR/$name.zsh"; then
      echo "Claude made no changes. Nothing saved."
      echo
      print -r -- "$summary"
      return 0
    fi
    _shellfun_claude_check "$file" || return 1
    _shellfun_save_edit "$file" "$name" "$REPLY" || return 1
    echo
    print -r -- "$summary"
  } always {
    rm -rf "$tmpdir"
  }
}

_shellfun_remove() {
  _shellfun_require "$1" || return 1
  rm -f "$SHELLFUN_DIR/$1.zsh"
  unfunction "$1" 2>/dev/null
  echo "Removed '$1'."
}

# Tab completion: subcommands, then function names for edit/remove
_shellfun_complete() {
  if (( CURRENT == 2 )); then
    compadd list edit remove help
  elif (( CURRENT == 3 )) && [[ "$words[2]" == (edit|remove|rm) ]]; then
    compadd -- "$SHELLFUN_DIR"/*.zsh(N:t:r)
  fi
}
(( $+functions[compdef] )) && compdef _shellfun_complete shellfun

# Load all saved custom functions
for _shellfun_file in "$SHELLFUN_DIR"/*.zsh(N); do
  source "$_shellfun_file"
done
unset _shellfun_file
