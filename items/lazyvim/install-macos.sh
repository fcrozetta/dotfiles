#!/bin/sh
# LazyVim on macOS. Homebrew installs tree-sitter (see item.conf); this puts the starter config in place.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"
# shellcheck source=items/lazyvim/starter.sh
. "$DOTFILES_ITEM_DIR/starter.sh"
