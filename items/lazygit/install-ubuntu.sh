#!/bin/sh
# lazygit from its GitHub release, the same version Homebrew installs on macOS: one program, which
# goes to ~/.local/opt/lazygit-<version>, linked in ~/.local/bin. Ubuntu 24.04's apt has no lazygit.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

version=0.68.0
# SHA-256 digests of the release assets, as GitHub lists them.
case $DOTFILES_ARCH in
  amd64)
    plat=x86_64
    sum=a6d8b2b1e193f5a51cd69d7f33009d38842e57740a38099deb0a2865cd7c58a4 ;;
  arm64)
    plat=arm64
    sum=13b33efd07da18bb72728c794aafbcd5a5f6dd21ad427a235e4edf161660ccce ;;
  *)
    warn "lazygit has no Linux download for $DOTFILES_ARCH"
    exit 1 ;;
esac

dest="$HOME/.local/opt/lazygit-$version"
if [ ! -x "$dest/lazygit" ]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  info "downloading lazygit $version"
  fetch_checked "https://github.com/jesseduffield/lazygit/releases/download/v$version/lazygit_${version}_linux_$plat.tar.gz" "$sum" "$tmp/lazygit.tar.gz"
  tar -xzf "$tmp/lazygit.tar.gz" -C "$tmp" lazygit
  mkdir -p "$dest"
  mv "$tmp/lazygit" "$dest/lazygit"
fi
link_bin "$dest/lazygit"
