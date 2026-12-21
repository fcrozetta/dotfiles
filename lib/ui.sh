# shellcheck shell=sh
# The widgets the dotfiles use to talk to the user. Item scripts can use them too.
#
#   Messages  ui_msg STYLE TEXT   STYLE is none, ok, info, warn or error
#             ui_title TEXT       a heading
#             ui_box LINE...      lines in a rounded box (ASCII text aligns best)
#             ui_table            tab-separated rows on stdin, first row is the header
#   Widgets   ui_choose           pick one
#             ui_pick             tick several; dependencies tick live
#             ui_confirm          yes or no
#             ui_input            type a line
#             ui_secret           type a line that is not shown
#
# Rules for every widget:
#   - The answer goes to stdout and the widget draws on the terminal, so x=$(ui_input ...) works.
#   - With nobody at the terminal (DOTFILES_INTERACTIVE is not 1) nothing is drawn: the widget prints
#     its default, or, without one, warns and returns 3. An item script that stops with exit 3 is
#     reported as skipped, so an unattended install never waits for an answer.
#   - Esc also returns 3. A widget that fails (fzf missing or broken) returns 2.
#   - ui_confirm returns 0 for yes and 1 for no.
#   - The menus use fzf (https://github.com/junegunn/fzf), pinned and downloaded on first use into
#     ~/.cache/dotfiles. A fzf from PATH and the user's FZF_DEFAULT_OPTS are ignored, so every
#     machine looks the same.
#
# Tests answer the widgets without a terminal: DOTFILES_UI_ANSWERS names a file with one answer per
# line (space-separated values for ui_pick, or <cancel>); DOTFILES_UI_LOG records what was asked.

UI_FZF_VERSION=0.76.0
ui_tab=$(printf '\t')

if [ -z "${NO_COLOR:-}" ] && [ -t 1 ]; then
  ui_esc=$(printf '\033')
  ui_reset="${ui_esc}[0m"
  ui_bold="${ui_esc}[1m"
  ui_purple="${ui_esc}[38;5;99m"
  ui_pink="${ui_esc}[38;5;212m"
  ui_green="${ui_esc}[38;5;42m"
  ui_yellow="${ui_esc}[38;5;214m"
  ui_red="${ui_esc}[38;5;203m"
else
  ui_reset='' ui_bold='' ui_purple='' ui_pink='' ui_green='' ui_yellow='' ui_red=''
fi

# ---------------------------------------------------------------------------------------------
# Messages

ui_msg() {
  case $1 in
    ok) printf '%s✓%s %s\n' "$ui_green" "$ui_reset" "$2" ;;
    info) printf '%s•%s %s\n' "$ui_purple" "$ui_reset" "$2" ;;
    warn) printf '%s!%s %s\n' "$ui_yellow" "$ui_reset" "$2" >&2 ;;
    error) printf '%s✗%s %s\n' "$ui_red" "$ui_reset" "$2" >&2 ;;
    *) printf '  %s\n' "$2" ;;
  esac
}

ui_title() {
  printf '%s%s%s%s\n' "$ui_bold" "$ui_pink" "$*" "$ui_reset"
}

ui_box() {
  printf '%s\n' "$@" | awk -v c="$ui_purple" -v r="$ui_reset" '
    { line[NR] = $0; if (length($0) > w) w = length($0) }
    END {
      bar = ""
      for (i = 0; i < w + 2; i++) bar = bar "─"
      print c "╭" bar "╮" r
      for (i = 1; i <= NR; i++) {
        s = line[i]
        while (length(s) < w) s = s " "
        print c "│" r " " s " " c "│" r
      }
      print c "╰" bar "╯" r
    }'
}

ui_table() {
  awk -F'\t' -v h="$ui_bold$ui_purple" -v r="$ui_reset" '
    {
      if (NF > cols) cols = NF
      for (i = 1; i <= NF; i++) {
        cell[NR, i] = $i
        if (length($i) > w[i]) w[i] = length($i)
      }
    }
    END {
      for (row = 1; row <= NR; row++) {
        out = ""
        for (i = 1; i <= cols; i++) {
          s = cell[row, i]
          if (i < cols) { while (length(s) < w[i]) s = s " "; s = s "  " }
          out = out s
        }
        if (row == 1) print h out r; else print out
      }
    }'
}

# ---------------------------------------------------------------------------------------------
# Plumbing

ui_interactive() {
  [ -n "${DOTFILES_UI_ANSWERS:-}" ] || [ "${DOTFILES_INTERACTIVE:-0}" = 1 ]
}

# ui_no_answer QUESTION DEFAULT: the answer when nobody can be asked.
ui_no_answer() {
  if [ -n "$2" ]; then
    printf '%s\n' "$2"
    return 0
  fi
  ui_msg warn "nobody to answer \"$1\", and it has no default"
  return 3
}

# ui_standin KIND QUESTION: answer from the test file instead of drawing. Offered lines come on stdin.
ui_standin() {
  {
    printf 'UI %s: %s\n' "$1" "$2"
    cat
  } >>"${DOTFILES_UI_LOG:-/dev/null}"
  _us=$(head -n 1 "$DOTFILES_UI_ANSWERS")
  tail -n +2 "$DOTFILES_UI_ANSWERS" >"$DOTFILES_UI_ANSWERS.rest"
  mv "$DOTFILES_UI_ANSWERS.rest" "$DOTFILES_UI_ANSWERS"
  if [ "$_us" = "<cancel>" ]; then return 3; fi
  if [ "$1" = input ]; then
    printf '%s\n' "$_us"
  else
    for _us_v in $_us; do printf '%s\n' "$_us_v"; done
  fi
}

# ui_lines ITEM...: "label|value" (or just "value") to "value<TAB>label" lines.
ui_lines() {
  for _ul in "$@"; do
    case $_ul in
      *'|'*) printf '%s\t%s\n' "${_ul##*|}" "${_ul%|*}" ;;
      *) printf '%s\t%s\n' "$_ul" "$_ul" ;;
    esac
  done
}

# ui_fzf_path: print the path of the pinned fzf, downloading it on first use.
ui_fzf_path() {
  _fp_dir="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/fzf-$UI_FZF_VERSION"
  if [ -x "$_fp_dir/fzf" ]; then
    printf '%s\n' "$_fp_dir/fzf"
    return 0
  fi
  # Checksums from the release's fzf_<version>_checksums.txt.
  case "${DOTFILES_OS:-}/${DOTFILES_ARCH:-}" in
    macos/arm64)
      _fp_plat=darwin_arm64
      _fp_sum=f081dc20c9f255b9ad1d4258f4b0cbb62a394783047202c0782f9c1497de1b0a ;;
    ubuntu/amd64)
      _fp_plat=linux_amd64
      _fp_sum=7eb7b8db41cd3d996979cc816e79221613aa841ab895943b4156fca44177d4a5 ;;
    ubuntu/arm64)
      _fp_plat=linux_arm64
      _fp_sum=1c392676742a34bbadbfd8d8b5223836016a6da9afdc35e6785e32d57d5e85b4 ;;
    *)
      ui_msg error "fzf has no download for ${DOTFILES_OS:-?}/${DOTFILES_ARCH:-?}"
      return 1 ;;
  esac
  ui_msg info "Downloading fzf $UI_FZF_VERSION, the menu tool, to $_fp_dir" >&2
  _fp_tmp=$(mktemp -d)
  if ! fetch_checked "https://github.com/junegunn/fzf/releases/download/v$UI_FZF_VERSION/fzf-$UI_FZF_VERSION-$_fp_plat.tar.gz" \
    "$_fp_sum" "$_fp_tmp/fzf.tar.gz" >&2; then
    rm -rf "$_fp_tmp"
    ui_msg error "could not get fzf, the menu tool"
    return 1
  fi
  tar -xzf "$_fp_tmp/fzf.tar.gz" -C "$_fp_tmp"
  mkdir -p "$_fp_dir"
  mv "$_fp_tmp/fzf" "$_fp_dir/fzf"
  rm -rf "$_fp_tmp"
  printf '%s\n' "$_fp_dir/fzf"
}

# ui_fzf ARG...: run the pinned fzf with the theme, ignoring the user's own fzf settings.
ui_fzf() {
  _uf=$(ui_fzf_path) || return 2
  (
    unset FZF_DEFAULT_OPTS FZF_DEFAULT_OPTS_FILE FZF_DEFAULT_COMMAND
    exec "$_uf" --layout reverse --height '~60%' --with-shell 'sh -c' \
      --pointer '>' --marker '✓' --gutter ' ' --info hidden --no-scrollbar --no-separator \
      --color 'header:99,pointer:212,marker:212,fg+:212,bg+:-1,hl:-1,hl+:-1,prompt:212,footer:241,preview-fg:244' \
      "$@"
  )
}

# ui_fzf_result STATUS: fzf's exit status as a widget's: 130 (Esc) and 1 (no match) become 3,
# anything else is an error (2).
ui_fzf_result() {
  case $1 in
    0) return 0 ;;
    1 | 130) ui_msg warn "cancelled"; return 3 ;;
    *) ui_msg error "the menu tool failed (fzf exit $1)"; return 2 ;;
  esac
}

# ---------------------------------------------------------------------------------------------
# Widgets

# ui_choose [--header TEXT] [--default VALUE] ITEM...
#   ITEM is "label|value" or "value". Prints the chosen value. The cursor starts on the default.
ui_choose() {
  _uc_header="" _uc_default=""
  while [ $# -gt 1 ]; do
    case $1 in
      --header) _uc_header=$2; shift 2 ;;
      --default) _uc_default=$2; shift 2 ;;
      *) break ;;
    esac
  done
  if ! ui_interactive; then ui_no_answer "$_uc_header" "$_uc_default"; return; fi
  if [ -n "${DOTFILES_UI_ANSWERS:-}" ]; then ui_lines "$@" | ui_standin choose "$_uc_header"; return; fi
  _uc_pos=$(ui_lines "$@" | awk -F'\t' -v d="$_uc_default" '$1 == d { print NR; exit }')
  _uc_rc=0
  _uc_out=$(ui_lines "$@" | ui_fzf --no-input --delimiter "$ui_tab" --with-nth 2 \
    --header "$_uc_header" --footer '↓↑ navigate • enter choose • esc cancel' \
    --bind "load:pos(${_uc_pos:-1})") || _uc_rc=$?
  ui_fzf_result "$_uc_rc" || return
  printf '%s\n' "${_uc_out%%"$ui_tab"*}"
}

# ui_confirm [--default yes|no] QUESTION: exit 0 for yes, 1 for no, 3 for no answer.
ui_confirm() {
  _ucf_default=""
  if [ "${1:-}" = --default ]; then
    _ucf_default=$2
    shift 2
  fi
  _ucf_answer=$(ui_choose --header "$1" --default "$_ucf_default" "Yes|yes" "No|no") || return
  [ "$_ucf_answer" = yes ]
}

# ui_input [--header TEXT] [--default VALUE] PROMPT: prints the typed line (the default if empty).
ui_input() {
  _ui_header="" _ui_default=""
  while [ $# -gt 1 ]; do
    case $1 in
      --header) _ui_header=$2; shift 2 ;;
      --default) _ui_default=$2; shift 2 ;;
      *) break ;;
    esac
  done
  if ! ui_interactive; then ui_no_answer "$1" "$_ui_default"; return; fi
  if [ -n "${DOTFILES_UI_ANSWERS:-}" ]; then ui_standin input "$1" </dev/null; return; fi
  _ui_rc=0
  _ui_out=$(ui_fzf --print-query --prompt "$1 > " --header "$_ui_header" --ghost "$_ui_default" \
    --footer 'enter confirm • esc cancel' --bind 'enter:print-query' </dev/null) || _ui_rc=$?
  ui_fzf_result "$_ui_rc" || return
  printf '%s\n' "${_ui_out:-$_ui_default}"
}

# ui_secret PROMPT: prints a line typed without being shown. Never log what it returns.
ui_secret() {
  if ! ui_interactive; then ui_no_answer "$1" ""; return; fi
  if [ -n "${DOTFILES_UI_ANSWERS:-}" ]; then ui_standin input "$1" </dev/null; return; fi
  (
    _us_c='' _us_r=''
    if [ -z "${NO_COLOR:-}" ]; then
      _us_c=$(printf '\033[38;5;212m')
      _us_r=$(printf '\033[0m')
    fi
    _us_old=$(stty -g </dev/tty)
    trap 'stty "$_us_old" </dev/tty; printf "\n" >/dev/tty; exit 130' INT TERM
    printf '%s%s >%s ' "$_us_c" "$1" "$_us_r" >/dev/tty
    stty -echo </dev/tty
    IFS= read -r _us_value </dev/tty || _us_value=""
    stty "$_us_old" </dev/tty
    printf '\n' >/dev/tty
    printf '%s\n' "$_us_value"
  ) || { ui_msg warn "cancelled"; return 3; }
}

# ui_icons: how the menus draw the macOS and Linux marks. DOTFILES_ICONS (nerd, emoji, letters)
# decides when set. Otherwise: nerd in kitty 0.36 or newer, which has a builtin Nerd Font; TERM
# tells kitty apart from a terminal that only inherited kitty's variables, like VS Code's (a font
# installed on this machine does not help a terminal that is not set to use it, or that runs
# elsewhere, as in a Codespace); emoji where the locale is UTF-8; letters everywhere else.
ui_icons() {
  case ${DOTFILES_ICONS:-} in
    nerd | emoji | letters) echo "$DOTFILES_ICONS"; return ;;
  esac
  if [ "${TERM:-}" = xterm-kitty ] && [ -n "${KITTY_INSTALLATION_DIR:-}" ] && [ -n "$(find "$KITTY_INSTALLATION_DIR/fonts" -name '*Nerd*' 2>/dev/null | head -1)" ]; then
    echo nerd
    return
  fi
  case ${LC_ALL:-${LC_CTYPE:-${LANG:-}}} in
    *[Uu][Tt][Ff]-8* | *[Uu][Tt][Ff]8*) echo emoji ;;
    *) echo letters ;;
  esac
}

# ui_pick_os [--header TEXT] --dir DIR ITEM...
#   One screen, a mark per system on every row: m ticks the highlighted row for macOS, l for Linux
#   (Ubuntu). ITEMs are "label|value" as for ui_pick. DIR holds, for OS macos and ubuntu: offer-OS
#   (the values that OS can have; a row's mark is blank where it cannot), deps-OS (as --deps, for
#   that OS) and sel-OS (ticked when the menu opens); and groups (as --groups). The ticking rules
#   are ui_pick's, applied to each OS on its own. Prints "OS VALUE" lines; group values never.
ui_pick_os() {
  _uo_header="" _uo_dir=""
  while [ $# -gt 1 ]; do
    case $1 in
      --header) _uo_header=$2; shift 2 ;;
      --dir) _uo_dir=$2; shift 2 ;;
      *) break ;;
    esac
  done
  if ! ui_interactive; then
    ui_no_answer "$_uo_header" ""
    return
  fi
  if [ -n "${DOTFILES_UI_ANSWERS:-}" ]; then
    # The stand-in answer names items per system, for example "macos: a b ubuntu: a c". Values a
    # system cannot have, and group rows, are dropped.
    _uo_rc=0
    _uo_out=$({
      ui_lines "$@"
      for _uo_os in macos ubuntu; do echo "SELECTED $_uo_os: $(tr '\n' ' ' <"$_uo_dir/sel-$_uo_os")"; done
    } | ui_standin pick "$_uo_header") || _uo_rc=$?
    _uo_os=""
    for _uo_v in $_uo_out; do
      case $_uo_v in
        macos: | ubuntu:) _uo_os=${_uo_v%:} ;;
        @*) ;;
        *) if [ -n "$_uo_os" ] && grep -qx -- "$_uo_v" "$_uo_dir/offer-$_uo_os"; then echo "$_uo_os $_uo_v"; fi ;;
      esac
    done
    return "$_uo_rc"
  fi
  UI_PICK_DIR=$(mktemp -d)
  export UI_PICK_DIR
  for _uo_f in offer-macos offer-ubuntu deps-macos deps-ubuntu sel-macos sel-ubuntu groups; do
    if [ -f "$_uo_dir/$_uo_f" ]; then cp "$_uo_dir/$_uo_f" "$UI_PICK_DIR/$_uo_f"; else : >"$UI_PICK_DIR/$_uo_f"; fi
  done
  ui_lines "$@" >"$UI_PICK_DIR/list"
  : >"$UI_PICK_DIR/skip"
  ui_icons >"$UI_PICK_DIR/icons"
  sh "$DOTFILES_ROOT/lib/ui-helper.sh" osinit
  sh "$DOTFILES_ROOT/lib/ui-helper.sh" render >"$UI_PICK_DIR/rows"
  _uo_legend=$(sh "$DOTFILES_ROOT/lib/ui-helper.sh" legend)
  # The helper runs inside fzf's own sh, so the paths stay in variables, never in these strings.
  # A key redraws the list with reload-sync. The rows never change order, so the cursor keeps its
  # place. Not --track: while it looks for the item again, fzf drops keys typed meanwhile.
  # shellcheck disable=SC2016
  _uo_helper='sh "$DOTFILES_ROOT/lib/ui-helper.sh"'
  _uo_rc=0
  ui_fzf --ansi --no-input --no-sort --delimiter "$ui_tab" --with-nth 2 \
    --header "${_uo_header:+$_uo_header  }$_uo_legend" \
    --footer 'm macOS • l Linux • ↓↑ navigate • enter save • esc cancel' \
    --preview "$_uo_helper ospreview {1}" --preview-window 'down,3,noborder' \
    --bind "m:execute-silent($_uo_helper toggle macos {1})+reload-sync($_uo_helper render)" \
    --bind "l:execute-silent($_uo_helper toggle ubuntu {1})+reload-sync($_uo_helper render)" \
    --bind 'enter:accept' \
    <"$UI_PICK_DIR/rows" >/dev/null || _uo_rc=$?
  _uo_out=""
  if [ "$_uo_rc" = 0 ]; then
    _uo_out=$(for _uo_os in macos ubuntu; do awk -v os="$_uo_os" 'NF { print os " " $1 }' "$UI_PICK_DIR/sel-$_uo_os"; done)
  fi
  rm -rf "$UI_PICK_DIR"
  ui_fzf_result "$_uo_rc" || return
  if [ -n "$_uo_out" ]; then printf '%s\n' "$_uo_out"; fi
}

# ui_pick [--header TEXT] [--default "V..."] [--selected "V..."] [--deps FILE] [--groups FILE]
#         [--skip "V..."] [--notes FILE] ITEM...
#   Prints the ticked values, one per line, or nothing.
#   --selected  values ticked when the menu opens
#   --default   the answer when nobody is at the terminal
#   --deps      lines "name dep...": direct dependencies. Ticking an item ticks everything it needs
#               that is in the list; unticking it unticks them again, unless an item ticked by hand
#               still needs them. Unticking an item that a ticked item needs is undone.
#   --groups    lines "group member...": the group's own row is one of the ITEMs. Ticking it ticks
#               every member; unticking it unticks them. It shows ticked while all members are.
#               Group values are never printed.
#   --skip      values never ticked automatically (for example, items already installed)
#   --notes     lines "name<TAB>text", shown under the list for the highlighted item
ui_pick() {
  _up_header="" _up_default="" _up_selected="" _up_deps="" _up_groups="" _up_skip="" _up_notes=""
  while [ $# -gt 1 ]; do
    case $1 in
      --header) _up_header=$2; shift 2 ;;
      --default) _up_default=$2; shift 2 ;;
      --selected) _up_selected=$2; shift 2 ;;
      --deps) _up_deps=$2; shift 2 ;;
      --groups) _up_groups=$2; shift 2 ;;
      --skip) _up_skip=$2; shift 2 ;;
      --notes) _up_notes=$2; shift 2 ;;
      *) break ;;
    esac
  done
  if ! ui_interactive; then
    # shellcheck disable=SC2086  # one value per word
    if [ -n "$_up_default" ]; then printf '%s\n' $_up_default; return 0; fi
    ui_no_answer "$_up_header" ""
    return
  fi
  if [ -n "${DOTFILES_UI_ANSWERS:-}" ]; then
    _up_rc=0
    _up_out=$({ ui_lines "$@"; echo "SELECTED: $_up_selected"; echo "SKIP: $_up_skip"; } |
      ui_standin pick "$_up_header") || _up_rc=$?
    if [ -n "$_up_out" ]; then printf '%s\n' "$_up_out" | ui_drop_groups "$_up_groups"; fi
    return "$_up_rc"
  fi
  UI_PICK_DIR=$(mktemp -d)
  export UI_PICK_DIR
  ui_lines "$@" >"$UI_PICK_DIR/list"
  if [ -n "$_up_deps" ]; then cp "$_up_deps" "$UI_PICK_DIR/deps"; else : >"$UI_PICK_DIR/deps"; fi
  if [ -n "$_up_groups" ]; then cp "$_up_groups" "$UI_PICK_DIR/groups"; else : >"$UI_PICK_DIR/groups"; fi
  if [ -n "$_up_notes" ]; then cp "$_up_notes" "$UI_PICK_DIR/notes"; else : >"$UI_PICK_DIR/notes"; fi
  # shellcheck disable=SC2086  # one value per word
  printf '%s\n' $_up_skip >"$UI_PICK_DIR/skip"
  # shellcheck disable=SC2086
  printf '%s\n' $_up_selected >"$UI_PICK_DIR/selected"
  : >"$UI_PICK_DIR/auto"
  # The helper runs inside fzf's own sh, so the paths stay in variables, never in these strings.
  # shellcheck disable=SC2016
  _up_helper='sh "$DOTFILES_ROOT/lib/ui-helper.sh"'
  _up_rc=0
  _up_out=$(ui_fzf --multi --no-input --no-sort --delimiter "$ui_tab" --with-nth 2 \
    --header "$_up_header" --footer 'x toggle • ↓↑ navigate • enter submit • esc cancel' \
    --preview "$_up_helper preview {1}" --preview-window 'down,3,noborder' \
    --bind "load:transform:$_up_helper preselect" \
    --bind "x:toggle+transform:$_up_helper tick {1} {+1}" \
    --bind "space:toggle+transform:$_up_helper tick {1} {+1}" \
    --bind "tab:toggle+transform:$_up_helper tick {1} {+1}" \
    --bind "enter:transform:$_up_helper enter" \
    <"$UI_PICK_DIR/list") || _up_rc=$?
  if [ "$_up_rc" = 0 ] && [ -n "$_up_out" ]; then
    _up_out=$(printf '%s\n' "$_up_out" | cut -f1 | ui_drop_groups "$UI_PICK_DIR/groups")
  fi
  rm -rf "$UI_PICK_DIR"
  ui_fzf_result "$_up_rc" || return
  if [ -n "$_up_out" ]; then printf '%s\n' "$_up_out"; fi
}

# ui_drop_groups [FILE]: copy stdin, minus the values that are groups in FILE ("group member...").
ui_drop_groups() {
  if [ -z "${1:-}" ] || [ ! -s "$1" ]; then
    cat
    return
  fi
  awk -v gf="$1" 'BEGIN { while ((getline l < gf) > 0) { split(l, a, " "); g[a[1]] = 1 } } !($1 in g)'
}
