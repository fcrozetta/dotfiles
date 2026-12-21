#!/bin/sh
# Fira Code from apt (fonts-firacode), and FiraCode Nerd Font from its release, checksum-pinned, in
# ~/.local/share/fonts/FiraCodeNerdFont. The Nerd Font adds the icons LazyVim and kitty-config use.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"
# shellcheck source=items/fira-code/fonts.sh
. "$DOTFILES_ITEM_DIR/fonts.sh"

rc=0
if [ "${DOTFILES_UPDATE:-0}" = 1 ] || ! font_present 'FiraCode-*'; then
  apt_install fonts-firacode || rc=$?
fi

version=3.5.1
# SHA-256 of FiraCode.tar.xz, as GitHub lists it.
sum=68e3bd6164864b8b514605bc34e3a87ac401c8c48682fcce6478c70263340207
dest="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/FiraCodeNerdFont"
if [ ! -f "$dest/.version" ] && font_present 'FiraCodeNerdFont*'; then
  info "FiraCode Nerd Font is already installed another way, so it was left alone"
elif [ "$(cat "$dest/.version" 2>/dev/null)" != "$version" ]; then
  # The release is a .tar.xz, and bare Ubuntu images have no xz.
  if ! have xz; then apt_install xz-utils || exit $?; fi
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  info "downloading FiraCode Nerd Font $version"
  fetch_checked "https://github.com/ryanoasis/nerd-fonts/releases/download/v$version/FiraCode.tar.xz" "$sum" "$tmp/FiraCode.tar.xz"
  mkdir -p "$tmp/font" "$dest"
  tar -xJf "$tmp/FiraCode.tar.xz" -C "$tmp/font"
  find "$tmp/font" -name '*.ttf' -exec cp {} "$dest/" \;
  echo "$version" >"$dest/.version"
  if have fc-cache; then fc-cache -f "$dest" >/dev/null 2>&1 || true; fi
fi
exit "$rc"
