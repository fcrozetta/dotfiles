#!/bin/sh
# Neovim from the official release, because apt's is too old (Debian 12 has 0.7, Ubuntu 24.04 0.9).
# It goes to ~/.local/opt/nvim-<version>, linked as ~/.local/bin/nvim: no root needed.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

version=0.13.0
# SHA-256 digests of the release assets, as GitHub lists them.
case $DOTFILES_ARCH in
  amd64)
    plat=x86_64
    sum=c5729f72f4e1928b5a986237f6b9e0751471724734389c3d6110dab857a805a0 ;;
  arm64)
    plat=arm64
    sum=2b7008f7f7dbf794b5d9e9a21422d629b4e46df98954b67eca1e0700c21f98b8 ;;
  *)
    warn "Neovim has no Linux download for $DOTFILES_ARCH"
    exit 1 ;;
esac

dest="$HOME/.local/opt/nvim-$version"
if [ ! -x "$dest/bin/nvim" ]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  info "downloading Neovim $version"
  fetch_checked "https://github.com/neovim/neovim/releases/download/v$version/nvim-linux-$plat.tar.gz" "$sum" "$tmp/nvim.tar.gz"
  tar -xzf "$tmp/nvim.tar.gz" -C "$tmp"
  mkdir -p "$HOME/.local/opt"
  mv "$tmp/nvim-linux-$plat" "$dest"
fi
link_bin "$dest/bin/nvim"
