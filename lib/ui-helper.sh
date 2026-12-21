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
# (this file is the helper's memory between keys).
#
# Each key runs this script once, so it starts few processes: the sets live in shell variables
# (space-separated, with a space at each end: " a b "), and awk runs once per question.
set -eu
d=$UI_PICK_DIR
cmd=$1
shift

offered=" $(cut -f1 "$d/list" | tr '\n' ' ') "
skips=" $(tr '\n' ' ' <"$d/skip") "
gnames=" $(awk '{ printf "%s ", $1 }' "$d/groups") "
auto=" $(tr '\n' ' ' <"$d/auto") "

has() {
  case $1 in *" $2 "*) return 0 ;; esac
  return 1
}
# remove SET NAME: print SET without NAME.
remove() {
  _r=" "
  for _x in $1; do
    if [ "$_x" != "$2" ]; then _r="$_r$_x "; fi
  done
  echo "$_r"
}
skipped() { has "$skips" "$1"; }
is_group() { has "$gnames" "$1"; }
is_auto() { has "$auto" "$1"; }
add_auto() { if ! is_auto "$1"; then auto="$auto$1 "; fi; }
drop() { auto=$(remove "$auto" "$1"); }
save_auto() {
  for _x in $auto; do echo "$_x"; done >"$d/auto"
}

# needs NAME...: everything the NAMEs need, each once, nearest first. With several NAMEs, the NAMEs
# themselves are left out.
needs() {
  awk -v want="$*" '
    { deps[$1] = ""; for (i = 2; i <= NF; i++) deps[$1] = deps[$1] " " $i }
    function visit(n,   k, i, p) {
      k = split(deps[n], p, " ")
      for (i = 1; i <= k; i++) if (!(p[i] in seen)) { seen[p[i]] = 1; print p[i]; visit(p[i]) }
    }
    END {
      k = split(want, w, " ")
      for (i = 1; i <= k; i++) seen[w[i]] = 1
      for (i = 1; i <= k; i++) visit(w[i])
    }' "$d/deps"
}

# hand SET: sets _hand to the items in SET that were ticked by hand (not group rows, not auto).
hand() {
  _hand=""
  for _h in $1; do
    if is_group "$_h" || is_auto "$_h"; then continue; fi
    _hand="$_hand $_h"
  done
}

# with_needs NAME: add to new what NAME needs that is offered and not skipped, as auto.
with_needs() {
  for _n in $(needs "$1"); do
    if skipped "$_n" || has "$new" "$_n" || ! has "$offered" "$_n"; then continue; fi
    new="$new$_n "
    add_auto "$_n"
  done
}

# prune: take out of new the auto items that no item ticked by hand needs any more.
prune() {
  hand "$new"
  # shellcheck disable=SC2086  # one name per word
  _keep=" $_hand $(if [ -n "$_hand" ]; then needs $_hand | tr '\n' ' '; fi) "
  for _t in $new; do
    if ! is_auto "$_t" || has "$_keep" "$_t"; then continue; fi
    new=$(remove "$new" "$_t")
    drop "$_t"
  done
}

# sync_groups: tick each group row in new exactly when all of its items not in skip are.
sync_groups() {
  while read -r _g _ms; do
    _all=1 _any=0
    for _m in $_ms; do
      if skipped "$_m"; then continue; fi
      _any=1
      if ! has "$new" "$_m"; then _all=0; break; fi
    done
    if [ "$_any" = 1 ] && [ "$_all" = 1 ]; then
      if ! has "$new" "$_g"; then new="$new$_g "; fi
    else
      new=$(remove "$new" "$_g")
    fi
  done <"$d/groups"
}

# emit OLD NEW LAST: the fzf actions that turn the ticks OLD into NEW, then LAST (an action).
# LAST may name a row as pos(=NAME). Prints nothing when nothing changes and LAST is empty.
emit() {
  {
    for _x in $2; do if ! has "$1" "$_x"; then echo "$_x select"; fi; done
    for _x in $1; do if ! has "$2" "$_x"; then echo "$_x deselect"; fi; done
  } | awk -v list="$d/list" -v last="$3" '
    BEGIN { while ((getline l < list) > 0) { split(l, f, "\t"); p[f[1]] = ++n } }
    ($1 in p) { s = s "+pos(" p[$1] ")+" $2 }
    END {
      if (last ~ /^pos\(=/) { name = substr(last, 6, length(last) - 6); last = (name in p) ? "pos(" p[name] ")" : "" }
      if (s != "" && last != "") print substr(s, 2) "+" last
      else if (s != "") print substr(s, 2)
      else if (last != "" && last !~ /^pos\(/) print last
    }'
}

case $cmd in
  preselect)
    # A saved selection lists dependencies too; those needed by another selected item count as auto,
    # so unticking what needed them unticks them as well.
    auto=" "
    while IFS= read -r n; do
      for m in $(needs "$n"); do
        if grep -qx -- "$m" "$d/selected"; then add_auto "$m"; fi
      done
    done <"$d/selected"
    save_auto
    new=" "
    while IFS= read -r n; do
      if [ -n "$n" ] && has "$offered" "$n"; then new="$new$n "; fi
    done <"$d/selected"
    sync_groups
    emit " " "$new" first
    ;;

  tick)
    cur=$1
    shift
    # With nothing ticked, fzf passes the cursor line as {+1}; the count tells the cases apart.
    if [ "${FZF_SELECT_COUNT:-0}" -gt 0 ]; then old=" $* "; else old=" "; fi
    new=$old
    if is_group "$cur"; then
      _ms=$(awk -v n="$cur" '$1 == n { for (i = 2; i <= NF; i++) printf "%s ", $i }' "$d/groups")
      if has "$old" "$cur"; then
        # Ticked: tick every item in the group, as if by hand, and what they need.
        for m in $_ms; do
          if skipped "$m"; then continue; fi
          drop "$m"
          if ! has "$new" "$m"; then new="$new$m "; fi
          with_needs "$m"
        done
      else
        for m in $_ms; do new=$(remove "$new" "$m"); done
        # Keep the items that an item ticked outside the group still needs.
        hand "$new"
        if [ -n "$_hand" ]; then
          # shellcheck disable=SC2086  # one name per word
          for n in $(needs $_hand); do
            if has "$old" "$n" && ! has "$new" "$n"; then
              new="$new$n "
              add_auto "$n"
            fi
          done
        fi
        prune
      fi
    elif has "$old" "$cur"; then
      # Ticked by hand, so it stays when what needed it goes.
      drop "$cur"
      with_needs "$cur"
    else
      # Unticked. Tick it again if a ticked item needs it.
      # shellcheck disable=SC2086  # one name per word
      if [ -n "${old# }" ] && needs $old | grep -qx -- "$cur"; then
        echo "select"
        exit 0
      fi
      drop "$cur"
      prune
    fi
    sync_groups
    save_auto
    emit "$old" "$new" "pos(=$cur)"
    ;;

  enter)
    if [ "${FZF_SELECT_COUNT:-0}" -gt 0 ]; then echo accept; else echo "become(true)"; fi
    ;;

  preview)
    name=$1
    if is_group "$name"; then
      awk -v n="$name" -v sf="$d/skip" '
        BEGIN { while ((getline l < sf) > 0) if (l != "") s[l] = 1 }
        $1 == n {
          for (i = 2; i <= NF; i++) { t = t (i > 2 ? ", " : "") $i; if ($i in s) k++ }
          print "items:     " t
          print "installed: " k + 0 " of " NF - 1 ". Ticking the row ticks the others; then untick what you do not want."
        }' "$d/groups"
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
