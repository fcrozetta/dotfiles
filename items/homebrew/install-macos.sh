#!/bin/sh
# Installs Homebrew with its official installer (https://brew.sh), which also installs the
# Xcode Command Line Tools (git, a C compiler) when they are missing.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

if [ "${DOTFILES_UPDATE:-0}" = 1 ]; then
  brew_env
  run brew update
  exit 0
fi

if ! is_interactive; then
  # Homebrew's own switch for unattended installs. It still needs sudo without a password.
  NONINTERACTIVE=1
  export NONINTERACTIVE
fi
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

# New login shells need Homebrew on PATH. This is the line Homebrew's installer tells you to add.
brew=$(brew_bin) || die "Homebrew's installer finished, but brew was not found"
if ! grep -qs 'brew shellenv' "$HOME/.zprofile"; then
  # shellcheck disable=SC2016  # the $(...) is written to the file, not run here
  printf '\n# Homebrew (added by dotfiles)\neval "$(%s shellenv)"\n' "$brew" >>"$HOME/.zprofile"
  info "added Homebrew to ~/.zprofile"
fi
