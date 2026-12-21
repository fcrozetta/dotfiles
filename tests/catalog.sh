#!/bin/sh
# Checks the catalog (items/) without installing anything:
#   - each item has a valid name, a description (no '|') and a category;
#   - each OS it claims has a way to install it: a brew or cask line or install-macos.sh for macos,
#     an apt line or install-ubuntu.sh for ubuntu (an empty os means both);
#   - needs and requires name things that exist, and an item with a script has a check;
#   - on a Mac with Homebrew, every brew and cask name exists, and casks that run a .pkg installer
#     (it asks for the admin password) say needs=root; with apt-get, every apt name exists.
#     Homebrew 7 will not read a package from a tap nobody trusted, so tap names (user/tap/name)
#     are looked up in the tap's files instead. This never changes Homebrew's trust list.
# Run it from anywhere: sh tests/catalog.sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
DOTFILES_ROOT=$root
DOTFILES_ITEMS="$root/items"
export DOTFILES_ROOT DOTFILES_ITEMS
. "$root/lib/common.sh"
. "$root/lib/catalog.sh"

# tap_file USER/TAP/NAME Formula|Casks: print the path of NAME.rb in the tapped repo, if it is there.
tap_file() {
  _tf_repo=$(brew --repository "${1%/*}" 2>/dev/null) || return 1
  [ -d "$_tf_repo" ] || return 1
  find "$_tf_repo" -name "${1##*/}.rb" -not -path '*/.git/*' | grep -F "/$2/" | head -1
}

fail=0
bad() {
  echo "FAIL  $*"
  fail=$((fail + 1))
}

for dir in "$root"/items/*/; do
  n=$(basename "$dir")
  case $n in *[!a-z0-9-]*) bad "$n: names use only a-z, 0-9 and -" ;; esac
  desc=$(conf_get "$n" description)
  if [ -z "$desc" ]; then bad "$n: no description"; fi
  case $desc in *'|'*) bad "$n: '|' in the description" ;; esac
  if [ -z "$(conf_get "$n" category)" ]; then bad "$n: no category"; fi
  os=$(conf_get "$n" os)
  for o in ${os:-macos ubuntu}; do
    case $o in
      macos)
        if [ -z "$(conf_get "$n" brew)$(conf_get "$n" cask)" ] && [ ! -f "$dir/install-macos.sh" ]; then
          bad "$n: claims macos, but has no brew or cask line and no install-macos.sh"
        fi ;;
      ubuntu)
        if [ -z "$(conf_get "$n" apt)" ] && [ ! -f "$dir/install-ubuntu.sh" ]; then
          bad "$n: claims ubuntu, but has no apt line and no install-ubuntu.sh"
        fi ;;
      *) bad "$n: unknown os '$o'" ;;
    esac
  done
  for need in $(conf_get "$n" needs); do
    case $need in gui | root) ;; *) bad "$n: unknown need '$need'" ;; esac
  done
  for req in $(conf_get "$n" requires); do
    if [ ! -f "$root/items/$req/item.conf" ]; then bad "$n: requires '$req', which is not an item"; fi
  done
  if ls "$dir"install-*.sh >/dev/null 2>&1 && [ -z "$(conf_get "$n" check)" ]; then
    bad "$n: has a script but no check="
  fi
done

if [ "$(uname -s)" = Darwin ] && brew_env 2>/dev/null; then
  export HOMEBREW_NO_AUTO_UPDATE=1
  brew --version | head -1
  DOTFILES_CATALOG_TMP=$(mktemp -d)
  trap 'rm -rf "$DOTFILES_CATALOG_TMP"' EXIT
  for n in $(catalog_names); do
    for f in $(conf_get "$n" brew) $(conf_get "$n" cask); do
      case $f in
        */*/*)
          if ! err=$(brew tap "${f%/*}" 2>&1 >/dev/null); then bad "$n: cannot tap ${f%/*}: $(echo "$err" | tail -1)"; fi ;;
      esac
    done
  done
  for n in $(catalog_names); do
    for f in $(conf_get "$n" brew); do
      case $f in
        */*/*)
          if [ -z "$(tap_file "$f" Formula)" ]; then bad "$n: the tap ${f%/*} has no formula '${f##*/}'"; fi ;;
        *)
          if ! err=$(brew info --json=v2 --formula "$f" 2>&1 >/dev/null); then
            bad "$n: no Homebrew formula '$f': $(echo "$err" | grep -v '^$' | tail -1)"
          fi ;;
      esac
    done
    for c in $(conf_get "$n" cask); do
      case $c in
        */*/*)
          if ! rb=$(tap_file "$c" Casks) || [ -z "$rb" ]; then
            bad "$n: the tap ${c%/*} has no cask '${c##*/}'"
            continue
          fi
          # A pkg stanza in the cask file means a .pkg installer.
          if grep -Eq '^[[:space:]]*pkg[[:space:]]' "$rb"; then json='"pkg"'; else json=""; fi ;;
        *)
          err="$DOTFILES_CATALOG_TMP/err"
          if ! json=$(brew info --json=v2 --cask "$c" 2>"$err"); then
            bad "$n: no Homebrew cask '$c': $(grep -v '^$' "$err" | tail -1)"
            continue
          fi ;;
      esac
      case $json in
        *'"pkg"'*)
          case " $(conf_get "$n" needs) " in
            *" root "*) ;;
            *) bad "$n: cask '$c' runs a .pkg installer (it asks for the admin password), so set needs=root" ;;
          esac ;;
      esac
    done
  done
  echo "checked the Homebrew names"
elif have apt-cache; then
  for n in $(catalog_names); do
    for p in $(conf_get "$n" apt); do
      if ! apt-cache show "$p" >/dev/null 2>&1; then bad "$n: no apt package '$p'"; fi
    done
  done
  echo "checked the apt names"
fi

echo "# catalog: $fail problems"
[ "$fail" -eq 0 ]
