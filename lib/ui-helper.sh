#!/bin/sh
# Runs inside fzf while ui_pick is open (see lib/ui.sh). Each command prints fzf actions or text.
#
#   preselect          tick the values in $UI_PICK_DIR/selected when the list loads
#   tick CUR TICKED... after CUR was toggled: tick what it needs; on an untick, undo it when a ticked
#                      item needs CUR, else untick what was ticked only because something needed it
#   enter              submit; with nothing ticked, submit nothing (fzf would return the cursor line)
#   preview NAME       the lines under the list for the highlighted item
#
# $UI_PICK_DIR holds: list (value<TAB>label, in menu order), deps (name dep...), skip, selected, notes,
# and auto: the items ticked only because something needed them (this file is the helper's memory).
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

case $cmd in
  preselect)
    # A saved selection lists dependencies too; those needed by another selected item count as auto,
    # so unticking what needed them unticks them as well.
    needed=$(while IFS= read -r n; do needs "$n"; done <"$d/selected")
    for n in $needed; do
      if grep -qx -- "$n" "$d/selected"; then echo "$n"; fi
    done | sort -u >"$d/auto"
    acts=""
    while IFS= read -r n; do
      p=$(pos "$n")
      if [ -n "$p" ]; then acts="$acts+pos($p)+select"; fi
    done <"$d/selected"
    echo "${acts#+}${acts:++}first"
    ;;

  tick)
    cur=$1
    shift
    # With nothing ticked, fzf passes the cursor line as {+1}; the count tells the cases apart.
    if [ "${FZF_SELECT_COUNT:-0}" -gt 0 ]; then ticked=" $* "; else ticked=" "; fi
    case $ticked in
      *" $cur "*)
        # Ticked by hand, so it stays when what needed it goes.
        drop "$cur"
        acts=""
        for n in $(needs "$cur"); do
          if grep -qx -- "$n" "$d/skip"; then continue; fi
          case $ticked in *" $n "*) continue ;; esac
          p=$(pos "$n")
          if [ -n "$p" ]; then
            acts="$acts+pos($p)+select"
            echo "$n" >>"$d/auto"
          fi
        done
        if [ -n "$acts" ]; then echo "${acts#+}+pos($(pos "$cur"))"; fi
        ;;
      *)
        # Unticked. Tick it again if a ticked item needs it.
        for t in $ticked; do
          if needs "$t" | grep -qx -- "$cur"; then
            echo "select"
            exit 0
          fi
        done
        drop "$cur"
        # Untick auto items that no item ticked by hand still needs.
        keep=" "
        for t in $ticked; do
          if ! grep -qx -- "$t" "$d/auto"; then keep="$keep$t $(needs "$t" | tr '\n' ' ')"; fi
        done
        acts=""
        for t in $ticked; do
          if ! grep -qx -- "$t" "$d/auto"; then continue; fi
          case $keep in *" $t "*) continue ;; esac
          p=$(pos "$t")
          if [ -n "$p" ]; then acts="$acts+pos($p)+deselect"; fi
          drop "$t"
        done
        if [ -n "$acts" ]; then echo "${acts#+}+pos($(pos "$cur"))"; fi
        ;;
    esac
    ;;

  enter)
    if [ "${FZF_SELECT_COUNT:-0}" -gt 0 ]; then echo accept; else echo "become(true)"; fi
    ;;

  preview)
    name=$1
    chain=$(needs "$name" | awk '{ s = s (NR > 1 ? " → " : "") $0 } END { print s }')
    by=$(awk -v n="$name" '{ for (i = 2; i <= NF; i++) if ($i == n) s = s (s == "" ? "" : ", ") $1 } END { print s }' "$d/deps")
    note=$(awk -F'\t' -v n="$name" '$1 == n { print $2; exit }' "$d/notes")
    if [ -n "$note" ]; then echo "$note"; fi
    echo "needs:     ${chain:-nothing}"
    echo "needed by: ${by:-nothing}"
    ;;
esac
