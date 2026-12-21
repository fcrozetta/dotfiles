#!/bin/sh
# Helix from its GitHub release, the same version Homebrew installs on macOS. It goes to
# ~/.local/opt/helix-<version> with its runtime folder (themes, queries, grammars) next to hx,
# where Helix looks for it; ~/.local/bin/hx is a link, which Helix follows to find it.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

version=25.07.1
# SHA-256 digests of the release assets, as GitHub lists them.
case $DOTFILES_ARCH in
  amd64)
    plat=x86_64
    sum=3f08e63ecd388fff657ad39722f88bb03dcf326f1f2da2700d99e1dc40ab2e8b ;;
  arm64)
    plat=aarch64
    sum=ce23fa8d395e633e3e54c052012f11965d91d8d5c2bfa659685f50430b4f8175 ;;
  *)
    warn "Helix has no Linux download for $DOTFILES_ARCH"
    exit 1 ;;
esac

dest="$HOME/.local/opt/helix-$version"
if [ ! -x "$dest/hx" ]; then
  # The release is a .tar.xz, and bare Ubuntu images have no xz.
  if ! have xz; then apt_install xz-utils || exit $?; fi
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  info "downloading Helix $version"
  fetch_checked "https://github.com/helix-editor/helix/releases/download/$version/helix-$version-$plat-linux.tar.xz" "$sum" "$tmp/helix.tar.xz"
  mkdir -p "$tmp/x"
  tar -xJf "$tmp/helix.tar.xz" -C "$tmp/x"
  mkdir -p "$HOME/.local/opt"
  mv "$tmp/x/helix-$version-$plat-linux" "$dest"
fi
link_bin "$dest/hx"
