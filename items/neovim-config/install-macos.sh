#!/bin/sh
# Installs the formula fcrozetta/tools/nvim-config, then runs its nvim-config-setup: it links ~/.config/nvim to the released config (moving a
# real folder aside as ~/.config/nvim.<timestamp>), installs its npm tools and syncs the plugins.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

conf="$HOME/.config/nvim"
if [ -d "$conf/.git" ]; then
  warn "$conf is a git checkout, so it was left alone. To use the released config, move it away first."
  exit 3
fi
brew_install fcrozetta/tools/nvim-config
nvim-config-setup
