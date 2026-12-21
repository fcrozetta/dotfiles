#!/bin/sh
# Runs inside fzf while ui_pick is open (see lib/ui.sh). Each command prints fzf actions or text.
#
#   preselect          tick the values in $UI_PICK_DIR/selected when the list loads
#   tick CUR TICKED... after CUR was toggled: work out what should be ticked (rules below) and
#                      print the fzf actions that get there
#   enter              submit; with nothing ticked, submit nothing (fzf would return the cursor line)
#   preview NAME       the lines under the list for the highlighted row
#
# One-screen mode (ui_pick_os, used by configure): each row has a mark per system, and the ticks
# live in files here, because fzf holds only one tick per row. Every key redraws the list.
#   osinit             keep the saved selections' names each OS offers; mark their auto items
#   toggle OS NAME     tick or untick NAME for OS (macos or ubuntu), with the rules below
#   render             print the rows with their two marks
#   ospreview NAME     the lines under the list for the highlighted row
#   legend             the two marks, for the header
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
# (this file is the helper's memory between keys). In one-screen mode, per OS: offer-OS (what OS
# can have), deps-OS, sel-OS (the ticks) and auto-OS; and icons (nerd, emoji or letters).
#
# Each key runs this script once, so it starts few processes: the sets live in shell variables
# (space-separated, with a space at each end: " a b "), and awk runs once per question.
set -eu
d=$UI_PICK_DIR
cmd=$1
shift

# load_set FILE: the names in FILE as a set; an empty set when there is no FILE.
load_set() {
  if [ -f "$1" ]; then echo " $(tr '\n' ' ' <"$1") "; else echo " "; fi
}
deps="$d/deps" autof="$d/auto"
offered=" $(cut -f1 "$d/list" | tr '\n' ' ') "
skips=$(load_set "$d/skip")
gnames=" $(awk '{ printf "%s ", $1 }' "$d/groups") "
auto=$(load_set "$autof")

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
  for _x in $auto; do echo "$_x"; done >"$autof"
}

# use_os OS: work on OS's ticks (one-screen mode).
use_os() {
  deps="$d/deps-$1" autof="$d/auto-$1" self="$d/sel-$1"
  offered=$(load_set "$d/offer-$1")
  auto=$(load_set "$autof")
}
save_sel() {
  for _x in $new; do echo "$_x"; done >"$self"
}
os_name() {
  if [ "$1" = macos ]; then echo macOS; else echo Linux; fi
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
    }' "$deps"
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
    sel=" $(tr '\n' ' ' <"$d/selected") "
    for n in $sel; do
      for m in $(needs "$n"); do
        if has "$sel" "$m"; then add_auto "$m"; fi
      done
    done
    save_auto
    new=" "
    for n in $sel; do
      if has "$offered" "$n"; then new="$new$n "; fi
    done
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

  osinit)
    for os in macos ubuntu; do
      use_os "$os"
      new=" "
      for n in $(load_set "$self"); do
        if has "$offered" "$n" && ! has "$new" "$n"; then new="$new$n "; fi
      done
      # A saved selection lists dependencies too; those another selected item needs count as auto.
      auto=" "
      for n in $new; do
        for m in $(needs "$n"); do
          if has "$new" "$m"; then add_auto "$m"; fi
        done
      done
      save_auto
      save_sel
    done
    ;;

  toggle)
    use_os "$1"
    cur=$2
    old=$(load_set "$self")
    new=$old
    if is_group "$cur"; then
      # The group's items this OS offers. Ticked unless all of them already are; then unticked.
      ms=""
      # shellcheck disable=SC2013  # one name per word
      for m in $(awk -v n="$cur" '$1 == n { for (i = 2; i <= NF; i++) print $i }' "$d/groups"); do
        if has "$offered" "$m" && ! skipped "$m"; then ms="$ms $m"; fi
      done
      if [ -z "$ms" ]; then exit 0; fi
      all=1
      for m in $ms; do
        if ! has "$old" "$m"; then all=0; break; fi
      done
      if [ "$all" = 0 ]; then
        for m in $ms; do
          drop "$m"
          if ! has "$new" "$m"; then new="$new$m "; fi
          with_needs "$m"
        done
      else
        for m in $ms; do new=$(remove "$new" "$m"); done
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
    elif ! has "$offered" "$cur"; then
      exit 0
    elif has "$old" "$cur"; then
      # Unticking. Not when another ticked item needs it.
      rest=$(remove "$old" "$cur")
      # shellcheck disable=SC2086  # one name per word
      if [ -n "${rest# }" ] && needs $rest | grep -qx -- "$cur"; then exit 0; fi
      new=$rest
      drop "$cur"
      prune
    else
      # Ticked by hand, so it stays when what needed it goes.
      new="$new$cur "
      drop "$cur"
      with_needs "$cur"
    fi
    save_auto
    save_sel
    ;;

  render | legend)
    esc=$(printf '\033')
    case $(cat "$d/icons" 2>/dev/null) in
      nerd)
        mac=$(printf '\357\205\271') lin=$(printf '\357\205\274')
        mon="${esc}[32m$mac${esc}[0m" lon="${esc}[32m$lin${esc}[0m" off="${esc}[2m.${esc}[0m" none=" " ;;
      emoji)
        mac=$(printf '\360\237\215\216') lin=$(printf '\360\237\220\247')
        mon=$mac lon=$lin off="${esc}[2m. ${esc}[0m" none="  " ;;
      *)
        mac=M lin=L
        mon="${esc}[32mM${esc}[0m" lon="${esc}[32mL${esc}[0m" off="${esc}[2m.${esc}[0m" none=" " ;;
    esac
    if [ "$cmd" = legend ]; then
      echo "$mac macOS  $lin Linux"
      exit 0
    fi
    # A row's mark for an OS: blank when the OS cannot have it; on when ticked (a group: when all
    # its items the OS can have are ticked); otherwise off.
    awk -F '\t' -v mon="$mon" -v lon="$lon" -v off="$off" -v none="$none" -v d="$d" '
      function loados(os,   f, l) {
        f = d "/offer-" os
        while ((getline l < f) > 0) if (l != "") offer[os SUBSEP l] = 1
        close(f)
        f = d "/sel-" os
        while ((getline l < f) > 0) if (l != "") sel[os SUBSEP l] = 1
        close(f)
      }
      function mark(v, os, on,   k, i, p, n, t) {
        if (v in grp) {
          k = split(grp[v], p, " ")
          n = 0; t = 0
          for (i = 1; i <= k; i++) if ((os SUBSEP p[i]) in offer) { n++; if ((os SUBSEP p[i]) in sel) t++ }
          if (n == 0) return none
          return (t == n) ? on : off
        }
        if (!((os SUBSEP v) in offer)) return none
        return ((os SUBSEP v) in sel) ? on : off
      }
      BEGIN {
        loados("macos"); loados("ubuntu")
        f = d "/groups"
        while ((getline l < f) > 0) { g = l; sub(/ .*/, "", g); sub(/^[^ ]+ */, "", l); grp[g] = l }
        close(f)
      }
      { print $1 "\t" mark($1, "macos", mon) " " mark($1, "ubuntu", lon) "  " $2 }' "$d/list"
    ;;

  ospreview)
    name=$1
    if is_group "$name"; then
      line="items:     $(awk -v n="$name" '$1 == n { for (i = 2; i <= NF; i++) s = s (i > 2 ? ", " : "") $i; print s }' "$d/groups")"
      echo "$line"
      counts=""
      for os in macos ubuntu; do
        use_os "$os"
        sel=$(load_set "$self")
        n=0 t=0
        # shellcheck disable=SC2013  # one name per word
        for m in $(awk -v g="$name" '$1 == g { for (i = 2; i <= NF; i++) print $i }' "$d/groups"); do
          if has "$offered" "$m"; then
            n=$((n + 1))
            if has "$sel" "$m"; then t=$((t + 1)); fi
          fi
        done
        if [ "$n" -gt 0 ]; then counts="$counts${counts:+ • }$(os_name "$os") $t of $n"; fi
      done
      echo "ticked:    ${counts:-none of these fit macOS or Linux}"
      echo "m or l ticks every item in it for that system; again unticks them all."
      exit 0
    fi
    by=""
    for os in macos ubuntu; do
      use_os "$os"
      if has "$offered" "$name"; then
        chain=$(needs "$name" | awk '{ s = s (NR > 1 ? " → " : "") $0 } END { print s }')
        printf '%-10s needs %s\n' "$(os_name "$os"):" "${chain:-nothing}"
        by="$by $(awk -v n="$name" '{ for (i = 2; i <= NF; i++) if ($i == n) print $1 }' "$deps")"
      else
        printf '%-10s not available\n' "$(os_name "$os"):"
      fi
    done
    # shellcheck disable=SC2086  # one name per word
    by=$(printf '%s\n' $by | sort -u | awk 'NF { s = s (s == "" ? "" : ", ") $0 } END { print s }')
    echo "needed by: ${by:-nothing}"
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
