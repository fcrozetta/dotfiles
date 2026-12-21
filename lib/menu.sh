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

# deps_file FILE [OS]: write "name dep..." for every item on OS (this system by default), after
# checking that the graph has no cycle.
deps_file() {
  # shellcheck disable=SC2046  # one name per word
  if ! resolve $(catalog_names) >/dev/null; then exit 1; fi
  for _df in $(catalog_names); do
    printf '%s %s\n' "$_df" "$(item_requires "$_df" "${2:-}")"
  done >"$1"
}

# item_label NAME EXTRA: the text shown for an item. '|' separates label and value in lib/ui.sh.
# Names are padded to the longest name in the catalog, so descriptions line up.
item_label() {
  if [ -z "${_il_w:-}" ]; then
    _il_w=$(catalog_names | awk '{ if (length($0) > w) w = length($0) } END { print w + 1 }')
  fi
  printf "%-${_il_w}s %s%s" "$1" "$(conf_get "$1" description)" "$2" | tr -d '|'
}

# menu_tree ROWS GROUPS: ROWS holds "name<TAB>label" lines. Prints the menu lines ("label|value"):
# items with no category first, then one row per category (value @category) with its items under
# it as a tree. Writes "@category member..." per category to GROUPS, for ui_pick --groups.
menu_tree() {
  _mt_tab=$(printf '\t')
  : >"$2"
  while IFS="$_mt_tab" read -r _mt_n _mt_l; do
    printf '%s\t%s\t%s\n' "$(conf_get "$_mt_n" category)" "$_mt_n" "$_mt_l"
  done <"$1" | LC_ALL=C sort -t "$_mt_tab" -k1,1 -k2,2 | awk -F'\t' -v groups="$2" '
    $1 == "" { print $3 "|" $2; next }
    {
      if (!($1 in n)) order[++k] = $1
      n[$1]++; m[$1, n[$1]] = $2; l[$1, n[$1]] = $3
    }
    END {
      for (i = 1; i <= k; i++) {
        c = order[i]
        g = "@" c
        print "▾ " c "|@" c
        for (j = 1; j <= n[c]; j++) {
          print (j < n[c] ? "  ├ " : "  └ ") l[c, j] "|" m[c, j]
          g = g " " m[c, j]
        }
        print g > groups
      }
    }'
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
  _rows="$DOTFILES_RUN_DIR/rows" _groups="$DOTFILES_RUN_DIR/groups" _lines="$DOTFILES_RUN_DIR/lines"
  deps_file "$_deps"
  : >"$_notes"
  : >"$_rows"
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
    printf '%s\t%s\n' "$_n" "$(item_label "$_n" "$_x")" >>"$_rows"
  done
  menu_tree "$_rows" "$_groups" >"$_lines"
  while IFS= read -r _l; do set -- "$@" "$_l"; done <"$_lines"
  if [ -n "$_hidden" ]; then info "Not offered, they do not fit this machine:$_hidden"; fi
  if [ $# -eq 0 ]; then
    log "No items to pick on this machine."
    install_run update
    return
  fi
  _picked=$(ui_pick --header "Pick items to install. Installed items are updated." \
    --deps "$_deps" --groups "$_groups" --skip "$_installed" --notes "$_notes" "$@") || { menu_stop $?; return; }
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

# cmd_configure: choose what the unattended install sets up on each system, on one screen, and save
# it to selection-macos.txt and selection-ubuntu.txt. Every item is listed; an item a system cannot
# have (its os=) has no mark there. needs= is not checked: the list is for other machines.
cmd_configure() {
  if [ ! -e "$DOTFILES_ROOT/.git" ]; then
    die "configure saves selection-macos.txt and selection-ubuntu.txt so you can commit them, but this copy is a download, not a git clone. Clone first: git clone https://github.com/$DOTFILES_REPO"
  fi
  require_terminal
  _cf="$DOTFILES_RUN_DIR/configure"
  mkdir -p "$_cf"
  for _os in macos ubuntu; do
    # Requirements differ by system (Homebrew is one only on macOS).
    deps_file "$_cf/deps-$_os" "$_os"
    : >"$_cf/offer-$_os"
    for _n in $(catalog_names); do
      if [ "$(conf_get "$_n" always)" = yes ]; then continue; fi
      _c_os=$(conf_get "$_n" os)
      case " ${_c_os:-$_os} " in *" $_os "*) echo "$_n" >>"$_cf/offer-$_os" ;; esac
    done
    read_selection "$_os" >"$_cf/sel-$_os"
  done
  _rows="$DOTFILES_RUN_DIR/rows" _lines="$DOTFILES_RUN_DIR/lines"
  : >"$_rows"
  for _n in $(catalog_names); do
    if [ "$(conf_get "$_n" always)" = yes ]; then continue; fi
    printf '%s\t%s\n' "$_n" "$(item_label "$_n" "")" >>"$_rows"
  done
  menu_tree "$_rows" "$_cf/groups" >"$_lines"
  set --
  while IFS= read -r _l; do set -- "$@" "$_l"; done <"$_lines"
  if [ $# -eq 0 ]; then
    log "The catalog has no items to choose from."
    return 0
  fi
  _picked=$(ui_pick_os --header "Pick what the unattended install sets up." --dir "$_cf" "$@") || { menu_stop $?; return; }
  for _os in macos ubuntu; do
    # shellcheck disable=SC2046  # one name per word
    write_selection "$_os" $(printf '%s\n' "$_picked" | awk -v os="$_os" '$1 == os { print $2 }')
  done
  info "Review them with: git diff -- selection-macos.txt selection-ubuntu.txt"
  info "Then commit, push and open a pull request."
}

# write_selection OS NAME...: replace OS's selection file with NAME...
write_selection() {
  _ws_os=$1
  shift
  _ws_f=$(selection_file "$_ws_os")
  {
    echo "# What the unattended install sets up on $_ws_os: ./install.sh with no arguments."
    echo "# One item name per line. Edit by hand, or run: ./install.sh configure"
    for _w in "$@"; do echo "$_w"; done
  } >"$_ws_f.tmp"
  mv "$_ws_f.tmp" "$_ws_f"
  ui_msg ok "Saved $# item(s) to ${_ws_f#"$DOTFILES_ROOT"/}"
}
