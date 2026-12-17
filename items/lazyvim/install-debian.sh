#!/bin/sh
# LazyVim on Debian/Ubuntu: git (required), a C compiler and tree-sitter (both optional: without them
# Treesitter parsers do not build), then the starter config.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

# Required: lazy.nvim clones every plugin with git. Without root this stops the item (exit 3).
apt_install git ca-certificates
# Optional: the compiler only builds Treesitter parsers, and LazyVim runs without them.
if ! apt_install gcc libc6-dev; then
  warn "no C compiler: LazyVim will run, but Treesitter parsers will not build"
fi

# tree-sitter's command line tool, from the official release (apt has none, or an old one).
version=0.27.3
case $DOTFILES_ARCH in
  amd64)
    plat=x64
    sum=7e2749220beb2aa6cfdde777b71539bd6dfbbcaf6ad5ecf5c2fe19eeeabb2c6e ;;
  arm64)
    plat=arm64
    sum=e6f441fac912f570d5acb20102207d72ed7dd45ce4f14db6396e1a72efbbb1e5 ;;
  *)
    warn "tree-sitter has no Linux download for $DOTFILES_ARCH"
    exit 1 ;;
esac
dest="$HOME/.local/opt/tree-sitter-$version"
if [ ! -x "$dest/tree-sitter" ]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  info "downloading tree-sitter $version"
  fetch_checked "https://github.com/tree-sitter/tree-sitter/releases/download/v$version/tree-sitter-linux-$plat.gz" "$sum" "$tmp/tree-sitter.gz"
  gunzip "$tmp/tree-sitter.gz"
  chmod 755 "$tmp/tree-sitter"
  mkdir -p "$dest"
  mv "$tmp/tree-sitter" "$dest/tree-sitter"
fi
# tree-sitter's arm64 builds need glibc 2.39 (Debian 13, Ubuntu 24.04 and newer), so on Debian 12
# arm64 it cannot run. Like the compiler, it is optional: LazyVim runs, parsers do not build.
if "$dest/tree-sitter" --version >/dev/null 2>&1; then
  link_bin "$dest/tree-sitter"
else
  warn "tree-sitter $version does not run on this system (its $DOTFILES_ARCH build needs a newer glibc). LazyVim will run, but Treesitter parsers will not build."
fi

# shellcheck source=items/lazyvim/starter.sh
. "$DOTFILES_ITEM_DIR/starter.sh"
