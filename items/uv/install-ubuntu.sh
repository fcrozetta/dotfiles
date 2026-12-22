#!/bin/sh
# uv from its GitHub release, the same version Homebrew installs on macOS. It goes to
# ~/.local/opt/uv-<version>; uv and uvx are linked in ~/.local/bin. Ubuntu's apt has no uv.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

version=0.14.0
# SHA-256 digests of the release assets, as GitHub lists them.
case $DOTFILES_ARCH in
  amd64)
    plat=x86_64
    sum=5ef099434875a9c9178db4c6d058b829f9b0619aaf9258ee38dec848acc216b9 ;;
  arm64)
    plat=aarch64
    sum=8c02faed8eca1fba99194a9ee56c4795ff78d894bb28559cc2898257d7a88fef ;;
  *)
    warn "uv has no Linux download for $DOTFILES_ARCH"
    exit 1 ;;
esac

dest="$HOME/.local/opt/uv-$version"
if [ ! -x "$dest/uv" ]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  info "downloading uv $version"
  fetch_checked "https://github.com/astral-sh/uv/releases/download/$version/uv-$plat-unknown-linux-gnu.tar.gz" "$sum" "$tmp/uv.tar.gz"
  mkdir -p "$tmp/x"
  tar -xzf "$tmp/uv.tar.gz" -C "$tmp/x"
  mkdir -p "$HOME/.local/opt"
  mv "$tmp/x/uv-$plat-unknown-linux-gnu" "$dest"
fi
link_bin "$dest/uv"
link_bin "$dest/uvx"
