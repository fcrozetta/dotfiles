# shellcheck shell=sh
# The interactive menus, built from the widgets in lib/ui.sh.
#
# Only these commands draw menus. The unattended install never does, so it cannot hang.

# require_terminal: the menus need a person at the terminal.
require_terminal() {
  if ui_interactive; then return 0; fi
  die "the menu needs a terminal. Without one, run: install.sh install NAME..."
}

# menu_stop STATUS: leave the menu. Esc and "no" (1, 3) are not errors; a failed widget (2) is.
menu_stop() {
  if [ "$1" = 2 ]; then return 2; fi
  return 0
}

# deps_file FILE: write "name dep..." for every item, after checking that the graph has no cycle.
deps_file() {
  # shellcheck disable=SC2046  # one name per word
  if ! resolve $(catalog_names) >/dev/null; then exit 1; fi
  for _df in $(catalog_names); do
    printf '%s %s\n' "$_df" "$(item_requires "$_df")"
  done >"$1"
}

# item_label NAME EXTRA: the text shown for an item. '|' separates label and value in lib/ui.sh.
item_label() {
  printf '%-16s %s%s' "$1" "$(conf_get "$1" description)" "$2" | tr -d '|'
}

cmd_menu() {
  require_terminal
  ui_box "dotfiles   $DOTFILES_OS/$DOTFILES_ARCH"
  _action=$(ui_choose --header "What do you want to do?" \
    "Install items on this machine|pick" \
    "Configure the default selection (saved in this repo)|configure") || { menu_stop $?; return; }
  case $_action in
    pick) cmd_pick ;;
    configure) cmd_configure ;;
  esac
}

# cmd_pick: tick items and install them now. Ticking an item ticks what it needs; ticking an
# installed item updates it. The always=yes items (Homebrew on macOS) install even if nothing is ticked.
cmd_pick() {
  require_terminal
  _deps="$DOTFILES_RUN_DIR/deps"
  _notes="$DOTFILES_RUN_DIR/notes"
  deps_file "$_deps"
  : >"$_notes"
  set --
  _hidden="" _installed=""
  for _n in $(catalog_names); do
    if [ "$(conf_get "$_n" always)" = yes ]; then continue; fi
    if ! item_fits "$_n" >/dev/null; then
      _hidden="$_hidden $_n"
      continue
    fi
    _x=""
    if item_installed "$_n"; then
      _x=" [installed]"
      _installed="$_installed $_n"
      printf '%s\tinstalled: ticking it updates it\n' "$_n" >>"$_notes"
    fi
    set -- "$@" "$(item_label "$_n" "$_x")|$_n"
  done
  if [ -n "$_hidden" ]; then info "Not offered, they do not fit this machine:$_hidden"; fi
  if [ $# -eq 0 ]; then
    log "No items to pick on this machine."
    install_run update
    return
  fi
  _picked=$(ui_pick --header "Pick items to install. Installed items are updated." \
    --deps "$_deps" --skip "$_installed" --notes "$_notes" "$@") || { menu_stop $?; return; }
  # shellcheck disable=SC2086  # one name per word
  set -- $_picked
  if [ $# -eq 0 ]; then
    log "Nothing picked."
    install_run update
    return
  fi
  if ! _plan=$(resolve "$@"); then exit 1; fi
  log "Plan"
  for _p in $_plan; do
    _tag=""
    case " $* " in *" $_p "*) ;; *) _tag=" (required)" ;; esac
    if ! _why=$(item_fits "$_p"); then
      ui_msg warn "$_p$_tag cannot install here: $_why"
    elif item_installed "$_p"; then
      info "$_p$_tag, installed"
    else
      info "$_p$_tag"
    fi
  done
  ui_confirm --default yes "Install now?" || { menu_stop $?; return; }
  install_run update "$@"
}

# cmd_configure: choose what the unattended install sets up, and save it to selection.txt.
cmd_configure() {
  if [ ! -e "$DOTFILES_ROOT/.git" ]; then
    die "configure saves selection.txt so you can commit it, but this copy is a download, not a git clone. Clone first: git clone https://github.com/$DOTFILES_REPO"
  fi
  require_terminal
  _deps="$DOTFILES_RUN_DIR/deps"
  deps_file "$_deps"
  set --
  for _n in $(catalog_names); do
    if [ "$(conf_get "$_n" always)" = yes ]; then continue; fi
    _c_os=$(conf_get "$_n" os)
    set -- "$@" "$(item_label "$_n" " (${_c_os:-any})")|$_n"
  done
  if [ $# -eq 0 ]; then
    log "The catalog has no items to choose from."
    return 0
  fi
  _picked=$(ui_pick --header "Pick what the unattended install sets up." \
    --selected "$(read_selection | tr '\n' ' ')" --deps "$_deps" "$@") || { menu_stop $?; return; }
  # shellcheck disable=SC2086  # one name per word
  write_selection $_picked
}

# write_selection NAME...: replace selection.txt with NAME...
write_selection() {
  {
    echo "# What the unattended install sets up: ./install.sh with no arguments."
    echo "# One item name per line. Edit by hand, or run: ./install.sh configure"
    for _w in "$@"; do echo "$_w"; done
  } >"$DOTFILES_SELECTION.tmp"
  mv "$DOTFILES_SELECTION.tmp" "$DOTFILES_SELECTION"
  ui_msg ok "Saved $# item(s) to ${DOTFILES_SELECTION#"$DOTFILES_ROOT"/}"
  info "Review it with: git diff -- selection.txt"
  info "Then commit, push and open a pull request."
}
