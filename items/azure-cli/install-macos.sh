#!/bin/sh
# The Azure CLI from Homebrew's cask. Homebrew used to have it as a formula; a Mac that still has
# that formula keeps it, because the cask would put az where the formula already did.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

if ! brew_env; then
  warn "Homebrew is not installed"
  exit 1
fi
if brew list --formula --versions azure-cli >/dev/null 2>&1; then
  warn "azure-cli is installed as a Homebrew formula, which Homebrew no longer updates, so it was left alone. To move to the cask: brew uninstall azure-cli && brew install --cask azure-cli"
  exit 3
fi
brew_install --cask azure-cli
