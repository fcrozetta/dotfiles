#!/bin/sh
# kitty from the official release, because apt's is old (Ubuntu 24.04 has 0.32). It goes to
# ~/.local/opt/kitty-<version>, with kitty and kitten linked in ~/.local/bin: no root needed.
# It also puts kitty in the desktop's app menu, as kitty's docs describe ("Desktop integration on
# Linux"), but only where there is no kitty.desktop yet.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

version=0.51.1
# SHA-256 digests of the release assets, as GitHub lists them.
case $DOTFILES_ARCH in
  amd64)
    plat=x86_64
    sum=d309be978f017dbdcccae175d281092fefe7c8bc64478fa620581604ab0b53c0 ;;
  arm64)
    plat=arm64
    sum=9c3e8e38a5068c511e3a94e065cbd2c5af4922d76d2d205d5084018e8572648d ;;
  *)
    warn "kitty has no Linux download for $DOTFILES_ARCH"
    exit 1 ;;
esac

dest="$HOME/.local/opt/kitty-$version"
if [ ! -x "$dest/bin/kitty" ]; then
  # The release is a .txz (tar and xz), and bare Ubuntu images have no xz.
  if ! have xz; then apt_install xz-utils || exit $?; fi
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  info "downloading kitty $version"
  fetch_checked "https://github.com/kovidgoyal/kitty/releases/download/v$version/kitty-$version-$plat.txz" "$sum" "$tmp/kitty.txz"
  mkdir -p "$tmp/kitty"
  tar -xJf "$tmp/kitty.txz" -C "$tmp/kitty"
  mkdir -p "$HOME/.local/opt"
  mv "$tmp/kitty" "$dest"
fi
link_bin "$dest/bin/kitty"
link_bin "$dest/bin/kitten"

# The menu entry points at ~/.local/bin/kitty and uses an icon copied into the user's icon theme,
# so it keeps working when a later version lands in another folder.
share="${XDG_DATA_HOME:-$HOME/.local/share}"
if [ ! -e "$share/applications/kitty.desktop" ]; then
  mkdir -p "$share/applications" "$share/icons/hicolor/256x256/apps"
  cp "$dest/share/icons/hicolor/256x256/apps/kitty.png" "$share/icons/hicolor/256x256/apps/kitty.png"
  sed -e "s|^Exec=kitty|Exec=$HOME/.local/bin/kitty|" -e "s|^TryExec=kitty|TryExec=$HOME/.local/bin/kitty|" \
    "$dest/share/applications/kitty.desktop" >"$share/applications/kitty.desktop"
  info "kitty is in the desktop's app menu"
fi
