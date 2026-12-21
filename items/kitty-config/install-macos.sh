#!/bin/sh
# Runs the formula's kitty-config-setup, which Homebrew cannot run itself (it writes outside its
# prefix). Setup keeps what is already there: it adds one managed include block to
# ~/.config/kitty/kitty.conf, links themes and kittens (never over a real file), leaves a theme
# picked with `kitten themes` alone, adds a block to ~/.zshrc if that file exists, and installs the
# Fira Code Nerd Font. It also asks a running kitty to reload its config.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

brew_env
kitty-config-setup
