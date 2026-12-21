#!/bin/sh
# mikefarah's yq, the one Homebrew installs on macOS, from its GitHub release: Ubuntu's apt yq is a
# different program with other options. It goes to ~/.local/opt/yq-<version>, linked in ~/.local/bin.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

version=4.55.1
# SHA-256 digests of the release assets, as GitHub lists them.
case $DOTFILES_ARCH in
  amd64) sum=6e92be74575f4a03255b0aff9f7fcba37071a26c955387d4f62ca21ed4e190e9 ;;
  arm64) sum=69d0349df0e6b6bcedc7261d4672c09169505fbbbce277e4a20dcec8ee7580e9 ;;
  *)
    warn "yq has no Linux download for $DOTFILES_ARCH"
    exit 1 ;;
esac

dest="$HOME/.local/opt/yq-$version"
if [ ! -x "$dest/yq" ]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  info "downloading yq $version"
  fetch_checked "https://github.com/mikefarah/yq/releases/download/v$version/yq_linux_$DOTFILES_ARCH" "$sum" "$tmp/yq"
  chmod +x "$tmp/yq"
  mkdir -p "$dest"
  mv "$tmp/yq" "$dest/yq"
fi
link_bin "$dest/yq"
if [ -x /usr/bin/yq ] && ! /usr/bin/yq --version 2>/dev/null | grep -q mikefarah; then
  warn "apt's yq (another program) is also installed, in /usr/bin. Which one runs depends on PATH order; remove it with: sudo apt remove yq"
fi
