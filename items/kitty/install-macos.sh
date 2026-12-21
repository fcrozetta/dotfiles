#!/bin/sh
# kitty from Homebrew's cask. A kitty.app put there another way (kitty's installer or its .dmg) is
# left alone: Homebrew will not install over it, so an update through here would only fail.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

if ! brew_env; then
  warn "Homebrew is not installed"
  exit 1
fi
if ! brew list --cask --versions kitty >/dev/null 2>&1; then
  for app in /Applications/kitty.app "$HOME/Applications/kitty.app"; do
    if [ -d "$app" ]; then
      warn "$app was not installed through Homebrew, so it was left alone. Update it the way it was installed (kitty's installer or its .dmg)."
      exit 3
    fi
  done
fi
brew_install --cask kitty
