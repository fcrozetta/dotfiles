# shellcheck shell=sh
# The item catalog and the installer loop.
#
# Each item is a folder: items/<name>/item.conf, plus optional install-<os>.sh scripts.
# item.conf is read with awk, never sourced, so it can only hold data.

# catalog_load: read every item.conf once, with one awk, into shell variables _c_<item>_<key> ('-'
# in names becomes '_'). Values are single-quoted for eval, so item.conf still only holds data.
# shellcheck disable=SC2153  # DOTFILES_ITEMS is set by install.sh
catalog_load() {
  _cl_code=$(awk '
    FNR == 1 { n = FILENAME; sub(/\/item\.conf$/, "", n); sub(/.*\//, "", n); gsub(/-/, "_", n) }
    /^[ \t]*#/ || /^[ \t]*$/ { next }
    n !~ /^[a-z0-9_]+$/ { next }
    {
      i = index($0, "=")
      if (i == 0) next
      key = substr($0, 1, i - 1)
      gsub(/^[ \t]+|[ \t]+$/, "", key)
      if (key !~ /^[a-z_]+$/) next
      val = substr($0, i + 1)
      gsub(/^[ \t]+|[ \t]+$/, "", val)
      gsub(/\047/, "\047\\\047\047", val)
      printf "_c_%s_%s=\047%s\047\n", n, key, val
    }' "$DOTFILES_ITEMS"/*/item.conf 2>/dev/null)
  eval "$_cl_code"
  _catalog_loaded=1
}

# conf_get ITEM KEY: print the value of KEY in items/ITEM/item.conf (empty when unset; the last
# line wins). No process is started: a full list or menu asks this hundreds of times.
conf_get() {
  if [ -z "${_catalog_loaded:-}" ]; then catalog_load; fi
  case $1$2 in '' | *[!a-z0-9_-]*) return 0 ;; esac
  _cg_n=$1 _cg_v=""
  while :; do
    case $_cg_n in
      *-*) _cg_v="$_cg_v${_cg_n%%-*}_"; _cg_n=${_cg_n#*-} ;;
      *) _cg_v="$_cg_v$_cg_n"; break ;;
    esac
  done
  eval "printf '%s\\n' \"\${_c_${_cg_v}_$2:-}\""
}

# catalog_names: print every item name, in alphabetical order.
# catalog_names: every item name, sorted (the glob alone puts neovim-config/ before neovim/).
catalog_names() {
  for _cn in "$DOTFILES_ITEMS"/*/item.conf; do
    if [ ! -f "$_cn" ]; then continue; fi
    _cn=${_cn%/item.conf}
    _cn=${_cn##*/}
    case $_cn in
      '' | *[!a-z0-9-]*) warn "ignoring item folder with an invalid name: $_cn" ;;
      *) printf '%s\n' "$_cn" ;;
    esac
  done | LC_ALL=C sort
}

# selection_file OS: the file that holds OS's default selection, for example selection-macos.txt.
selection_file() {
  echo "$DOTFILES_SELECTION_DIR/selection-$1.txt"
}

# read_selection [OS]: print the item names in OS's selection file, this system's by default
# (comments and blank lines ignored).
read_selection() {
  _rs=$(selection_file "${1:-$DOTFILES_OS}")
  if [ -f "$_rs" ]; then
    awk '{ sub(/#.*/, ""); for (i = 1; i <= NF; i++) print $i }' "$_rs"
  fi
}

# known_only NAME...: print the names that exist in the catalog; warn about the rest.
known_only() {
  _ko_all=" $(catalog_names | tr '\n' ' ') "
  for _ko in "$@"; do
    case $_ko_all in
      *" $_ko "*) printf '%s\n' "$_ko" ;;
      *) warn "unknown item, skipped: $_ko" ;;
    esac
  done
}

# item_requires ITEM [OS]: print the items ITEM needs first on OS (this system by default). On
# macOS, an item with Homebrew packages also needs the homebrew item.
item_requires() {
  _ir=$(conf_get "$1" requires)
  if [ "${2:-$DOTFILES_OS}" = macos ] && [ "$1" != homebrew ] \
    && [ -n "$(conf_get "$1" brew)$(conf_get "$1" cask)" ]; then
    _ir="homebrew $_ir"
  fi
  # shellcheck disable=SC2086  # unquoted on purpose: trims spaces
  echo $_ir
}

# item_fits ITEM: true when ITEM can install on this machine; otherwise prints why not.
item_fits() {
  _if_os=$(conf_get "$1" os)
  if [ -n "$_if_os" ]; then
    case " $_if_os " in
      *" $DOTFILES_OS "*) ;;
      *) echo "only for $_if_os"; return 1 ;;
    esac
  fi
  for _if_need in $(conf_get "$1" needs); do
    case $_if_need in
      gui)
        if ! has_gui; then echo "needs a graphical desktop"; return 1; fi ;;
      root) ;; # the admin password: whether this run can ask for it is checked by install_run
      *)
        echo "needs '$_if_need', which this installer does not know"; return 1 ;;
    esac
  done
  return 0
}

# item_installed ITEM: true when ITEM is already installed. Uses the item's check= command;
# without one, checks that all of its packages for this OS are installed.
item_installed() {
  _ii_check=$(conf_get "$1" check)
  if [ -n "$_ii_check" ]; then
    sh -c "$_ii_check" >/dev/null 2>&1
    return $?
  fi
  _ii_found=0
  case $DOTFILES_OS in
    macos)
      brew_env 2>/dev/null || return 1
      for _ii_p in $(conf_get "$1" brew); do
        brew_has formula "$_ii_p" || return 1
        _ii_found=1
      done
      for _ii_p in $(conf_get "$1" cask); do
        brew_has cask "$_ii_p" || return 1
        _ii_found=1
      done
      ;;
    ubuntu)
      for _ii_p in $(conf_get "$1" apt); do
        if [ -n "$(apt_missing "$_ii_p")" ]; then return 1; fi
        _ii_found=1
      done
      ;;
  esac
  [ "$_ii_found" = 1 ]
}

# resolve NAME...: print NAME... plus everything they require, dependencies first.
# Fails on a dependency cycle or on a requirement that is not in the catalog.
resolve() {
  for _rn in $(catalog_names); do
    printf '%s %s\n' "$_rn" "$(item_requires "$_rn")"
  done | awk -v want="$*" '
    { known[$1] = 1; d = ""; for (i = 2; i <= NF; i++) d = d " " $i; deps[$1] = d }
    function visit(n, from,   k, i, parts) {
      if (state[n] == 2) return 1
      if (state[n] == 1) { err = "dependency cycle involving " n; return 0 }
      if (!(n in known)) {
        err = "unknown item: " n
        if (from != "") err = err " (required by " from ")"
        return 0
      }
      state[n] = 1
      k = split(deps[n], parts, " ")
      for (i = 1; i <= k; i++) if (!visit(parts[i], n)) return 0
      state[n] = 2
      order[++count] = n
      return 1
    }
    END {
      k = split(want, w, " ")
      for (i = 1; i <= k; i++) if (!visit(w[i], "")) { print "error: " err > "/dev/stderr"; exit 1 }
      for (i = 1; i <= count; i++) print order[i]
    }'
}

# install_item ITEM UPDATE: install one item: its packages, then its install-<os>.sh script.
# Returns 0 on success, 3 when it was skipped (for example, no root for its packages), else 1.
install_item() {
  _it=$1
  if [ "$2" = 1 ]; then log "$_it (update)"; else log "$_it"; fi
  DOTFILES_ITEM=$_it
  DOTFILES_ITEM_DIR="$DOTFILES_ITEMS/$_it"
  DOTFILES_UPDATE=$2
  export DOTFILES_ITEM DOTFILES_ITEM_DIR DOTFILES_UPDATE
  case $DOTFILES_OS in
    macos)
      _it_f=$(conf_get "$_it" brew)
      _it_c=$(conf_get "$_it" cask)
      # shellcheck disable=SC2086  # split package lists into arguments
      if [ -n "$_it_f" ]; then brew_install $_it_f || return $?; fi
      # shellcheck disable=SC2086
      if [ -n "$_it_c" ]; then brew_install --cask $_it_c || return $?; fi
      ;;
    ubuntu)
      _it_a=$(conf_get "$_it" apt)
      # shellcheck disable=SC2086
      if [ -n "$_it_a" ]; then apt_install $_it_a || return $?; fi
      ;;
  esac
  _it_s="$DOTFILES_ITEM_DIR/install-$DOTFILES_OS.sh"
  if [ -f "$_it_s" ]; then
    if dry_run; then
      info "would run: ${_it_s#"$DOTFILES_ROOT"/}"
    else
      sh -eu "$_it_s" || return $?
    fi
  fi
  return 0
}

# skip ITEM REASON
skip() {
  ui_msg info "$1: skipped, $2"
  _skipped="$_skipped $1"
}

# install_run MODE NAME...: install NAME..., their requirements, and the always=yes items.
#   MODE auto:   install what is missing and leave installed items alone (the unattended default)
#   MODE update: also re-run the named items that are already installed, which updates them
install_run() {
  _mode=$1
  shift
  _always=""
  for _n in $(catalog_names); do
    if [ "$(conf_get "$_n" always)" = yes ] && item_fits "$_n" >/dev/null; then
      _always="$_always $_n"
    fi
  done
  _wanted=$(known_only "$@" | tr '\n' ' ')
  # shellcheck disable=SC2086  # split name lists into arguments
  if ! _order=$(resolve $_always $_wanted); then exit 1; fi
  if [ -z "$_order" ]; then
    log "Nothing to install."
    return 0
  fi
  _ok=" " _new="" _updated="" _had="" _skipped="" _failed=""
  for _n in $_order; do
    _blocked=""
    for _d in $(item_requires "$_n"); do
      case $_ok in
        *" $_d "*) ;;
        *) _blocked=$_d; break ;;
      esac
    done
    # The item's own reason comes first: an item for another OS says so, not that it lacks a requirement.
    if ! _why=$(item_fits "$_n"); then skip "$_n" "$_why"; continue; fi
    if [ -n "$_blocked" ]; then skip "$_n" "it needs $_blocked, which is not installed"; continue; fi
    _upd=0
    if item_installed "$_n"; then
      if [ "$_mode" = update ]; then
        case " $_wanted " in *" $_n "*) _upd=1 ;; esac
      fi
      if [ "$_upd" = 0 ]; then
        info "$_n: already installed"
        _ok="$_ok$_n "
        _had="$_had $_n"
        continue
      fi
    fi
    case " $(conf_get "$_n" needs) " in
      *" root "*)
        if ! dry_run && ! can_root; then
          skip "$_n" "it asks for the admin password (sudo), and nobody is here to type it"
          continue
        fi ;;
    esac
    if install_item "$_n" "$_upd"; then
      _ok="$_ok$_n "
      if [ "$_upd" = 1 ]; then _updated="$_updated $_n"; else _new="$_new $_n"; fi
    else
      _rc=$?
      if [ "$_rc" = 3 ]; then
        skip "$_n" "see the warning above"
      else
        warn "$_n failed (exit $_rc)"
        _failed="$_failed $_n"
      fi
    fi
  done
  log "Summary"
  if [ -n "$_new" ]; then ui_msg ok "installed:$_new"; fi
  if [ -n "$_updated" ]; then ui_msg ok "updated:$_updated"; fi
  if [ -n "$_had" ]; then info "already installed:$_had"; fi
  if [ -n "$_skipped" ]; then ui_msg info "skipped:$_skipped"; fi
  if [ -n "$_failed" ]; then ui_msg error "failed:$_failed"; fi
  if dry_run; then info "(dry run: nothing was changed)"; fi
  [ -z "$_failed" ]
}

# cmd_list: print the catalog and each item's state on this machine.
cmd_list() {
  {
    printf 'ITEM\tOS\tSTATE\tREQUIRES\tCATEGORY\tDESCRIPTION\n'
    # Grouped by category, like the menus.
    for _n in $(for _c in $(catalog_names); do printf '%s\t%s\n' "$(conf_get "$_c" category)" "$_c"; done |
      LC_ALL=C sort -t "$(printf '\t')" -k1,1 -k2,2 | cut -f2); do
      _l_os=$(conf_get "$_n" os)
      if ! item_fits "$_n" >/dev/null; then
        _l_state=n/a
      elif item_installed "$_n"; then
        _l_state=installed
      else
        _l_state=-
      fi
      if [ "$(conf_get "$_n" always)" = yes ]; then _l_state="$_l_state*"; fi
      _l_req=$(item_requires "$_n")
      _l_cat=$(conf_get "$_n" category)
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$_n" "${_l_os:-any}" "$_l_state" "${_l_req:--}" "${_l_cat:--}" "$(conf_get "$_n" description)"
    done
  } | ui_table
  info "* always installed on its OS.  n/a: does not fit this machine."
}
