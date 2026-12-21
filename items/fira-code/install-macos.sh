#!/bin/sh
# Fira Code and FiraCode Nerd Font from Homebrew's casks. A font already installed another way (for
# example copied into ~/Library/Fonts) is left alone: Homebrew will not install over it.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"
# shellcheck source=items/fira-code/fonts.sh
. "$DOTFILES_ITEM_DIR/fonts.sh"

if ! brew_env; then
  warn "Homebrew is not installed"
  exit 1
fi
for spec in "font-fira-code FiraCode-*" "font-fira-code-nerd-font FiraCodeNerdFont*"; do
  cask=${spec%% *}
  pattern=${spec#* }
  if ! brew list --cask --versions "$cask" >/dev/null 2>&1 && font_present "$pattern"; then
    info "$cask: the font is already installed, not through Homebrew, so it was left alone"
    continue
  fi
  brew_install --cask "$cask"
done
