#!/bin/sh
# Runs inside fzf while ui_pick is open (see lib/ui.sh). Each command prints fzf actions or text.
#
#   preselect          tick the values in $UI_PICK_DIR/selected when the list loads
#   tick CUR TICKED... after CUR was toggled: work out what should be ticked (rules below) and
#                      print the fzf actions that get there
#   enter              submit; with nothing ticked, submit nothing (fzf would return the cursor line)
#   preview NAME       the lines under the list for the highlighted row
#
# Rules:
#   - Ticking an item ticks what it needs. Unticking it unticks what was ticked only because
#     something needed it, unless an item ticked by hand still needs that.
#   - Unticking an item that a ticked item needs is undone.
#   - Ticking a group row ticks all its items; unticking it unticks them, except those an item
#     ticked outside the group needs. A group row is ticked while all of its items are.
#   - Items in skip (already installed) are never ticked automatically.
#
# $UI_PICK_DIR holds: list (value<TAB>label, in menu order), deps (name dep...), groups (group
# member...), skip, selected, notes, and auto: the items ticked only because something needed them
# (this file is the helper's memory).
set -eu
d=$UI_PICK_DIR
cmd=$1
shift

# pos NAME: the line of NAME in the menu, or nothing when it is not offered.
pos() {
  awk -F'\t' -v n="$1" '$1 == n { print NR; exit }' "$d/list"
}

# needs NAME: everything NAME needs, nearest first, each once.
needs() {
  awk -v want="$1" '
    { deps[$1] = ""; for (i = 2; i <= NF; i++) deps[$1] = deps[$1] " " $i }
    function visit(n,   k, i, p) {
      k = split(deps[n], p, " ")
      for (i = 1; i <= k; i++) if (!(p[i] in seen)) { seen[p[i]] = 1; print p[i]; visit(p[i]) }
    }
    END { seen[want] = 1; visit(want) }' "$d/deps"
}

# drop NAME: NAME is no longer in auto.
drop() {
  grep -vx -- "$1" "$d/auto" >"$d/auto.new" || true
  mv "$d/auto.new" "$d/auto"
}

is_auto() { grep -qx -- "$1" "$d/auto"; }
skipped() { grep -qx -- "$1" "$d/skip"; }
is_group() { awk -v n="$1" '$1 == n { f = 1 } END { exit !f }' "$d/groups"; }
members() { awk -v n="$1" '$1 == n { for (i = 2; i <= NF; i++) print $i }' "$d/groups"; }

# Sets are space-separated names with a space at each end: " a b ".
has() {
  case $1 in *" $2 "*) return 0 ;; esac
  return 1
}
remove() {
  _r=" "
  for _x in $1; do
    if [ "$_x" != "$2" ]; then _r="$_r$_x "; fi
  done
  echo "$_r"
}

# hand SET: the items in SET that were ticked by hand (not group rows, not auto).
hand() {
  for _h in $1; do
    if is_group "$_h" || is_auto "$_h"; then continue; fi
    echo "$_h"
  done
}

# with_needs SET NAME: SET plus what NAME needs that is offered and not skipped; those go to auto.
with_needs() {
  _w=$1
  for _n in $(needs "$2"); do
    if skipped "$_n" || has "$_w" "$_n" || [ -z "$(pos "$_n")" ]; then continue; fi
    _w="$_w$_n "
    echo "$_n" >>"$d/auto"
  done
  echo "$_w"
}

# prune SET: SET without the auto items that no item ticked by hand needs any more.
prune() {
  _p=$1
  _keep=" "
  for _h in $(hand "$_p"); do _keep="$_keep$_h $(needs "$_h" | tr '\n' ' ')"; done
  for _t in $_p; do
    if ! is_auto "$_t" || has "$_keep" "$_t"; then continue; fi
    _p=$(remove "$_p" "$_t")
    drop "$_t"
  done
  echo "$_p"
}

# sync_groups SET: SET with each group row ticked exactly when all of its items not in skip are.
sync_groups() {
  _s=$1
  while read -r _g _ms; do
    _all=1 _any=0
    for _m in $_ms; do
      if skipped "$_m"; then continue; fi
      _any=1
      if ! has "$_s" "$_m"; then _all=0; break; fi
    done
    if [ "$_any" = 1 ] && [ "$_all" = 1 ]; then
      if ! has "$_s" "$_g"; then _s="$_s$_g "; fi
    else
      _s=$(remove "$_s" "$_g")
    fi
  done <"$d/groups"
  echo "$_s"
}

# emit OLD NEW CUR: the fzf actions that turn the ticks OLD into NEW, ending on CUR's line.
emit() {
  _a=""
  for _x in $2; do
    if has "$1" "$_x"; then continue; fi
    _p=$(pos "$_x")
    if [ -n "$_p" ]; then _a="$_a+pos($_p)+select"; fi
  done
  for _x in $1; do
    if has "$2" "$_x"; then continue; fi
    _p=$(pos "$_x")
    if [ -n "$_p" ]; then _a="$_a+pos($_p)+deselect"; fi
  done
  if [ -n "$_a" ]; then echo "${_a#+}+pos($(pos "$3"))"; fi
}

case $cmd in
  preselect)
    # A saved selection lists dependencies too; those needed by another selected item count as auto,
    # so unticking what needed them unticks them as well.
    needed=$(while IFS= read -r n; do needs "$n"; done <"$d/selected")
    for n in $needed; do
      if grep -qx -- "$n" "$d/selected"; then echo "$n"; fi
    done | sort -u >"$d/auto"
    new=" "
    while IFS= read -r n; do
      if [ -n "$n" ] && [ -n "$(pos "$n")" ]; then new="$new$n "; fi
    done <"$d/selected"
    new=$(sync_groups "$new")
    acts=""
    for n in $new; do acts="$acts+pos($(pos "$n"))+select"; done
    echo "${acts#+}${acts:++}first"
    ;;

  tick)
    cur=$1
    shift
    # With nothing ticked, fzf passes the cursor line as {+1}; the count tells the cases apart.
    if [ "${FZF_SELECT_COUNT:-0}" -gt 0 ]; then old=" $* "; else old=" "; fi
    new=$old
    if is_group "$cur"; then
      if has "$old" "$cur"; then
        # Ticked: tick every item in the group, as if by hand, and what they need.
        for m in $(members "$cur"); do
          if skipped "$m"; then continue; fi
          drop "$m"
          if ! has "$new" "$m"; then new="$new$m "; fi
          new=$(with_needs "$new" "$m")
        done
      else
        for m in $(members "$cur"); do new=$(remove "$new" "$m"); done
        # Keep the items that an item ticked outside the group still needs.
        for h in $(hand "$new"); do
          for n in $(needs "$h"); do
            if has "$old" "$n" && ! has "$new" "$n"; then
              new="$new$n "
              echo "$n" >>"$d/auto"
            fi
          done
        done
        new=$(prune "$new")
      fi
    elif has "$old" "$cur"; then
      # Ticked by hand, so it stays when what needed it goes.
      drop "$cur"
      new=$(with_needs "$new" "$cur")
    else
      # Unticked. Tick it again if a ticked item needs it.
      for t in $old; do
        if needs "$t" | grep -qx -- "$cur"; then
          echo "select"
          exit 0
        fi
      done
      drop "$cur"
      new=$(prune "$new")
    fi
    new=$(sync_groups "$new")
    emit "$old" "$new" "$cur"
    ;;

  enter)
    if [ "${FZF_SELECT_COUNT:-0}" -gt 0 ]; then echo accept; else echo "become(true)"; fi
    ;;

  preview)
    name=$1
    if is_group "$name"; then
      echo "items:     $(members "$name" | awk '{ s = s (NR > 1 ? ", " : "") $0 } END { print s }')"
      echo "Ticking it ticks them all (except installed ones); then untick what you do not want."
      exit 0
    fi
    chain=$(needs "$name" | awk '{ s = s (NR > 1 ? " → " : "") $0 } END { print s }')
    by=$(awk -v n="$name" '{ for (i = 2; i <= NF; i++) if ($i == n) s = s (s == "" ? "" : ", ") $1 } END { print s }' "$d/deps")
    note=$(awk -F'\t' -v n="$name" '$1 == n { print $2; exit }' "$d/notes")
    if [ -n "$note" ]; then echo "$note"; fi
    echo "needs:     ${chain:-nothing}"
    echo "needed by: ${by:-nothing}"
    ;;
esac
