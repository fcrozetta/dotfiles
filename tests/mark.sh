#!/bin/sh
# Shared install script for the test items: records the item (and whether it was an update)
# in $HOME/.t/order, and leaves a marker file that the item's check= looks for.
set -eu
mkdir -p "$HOME/.t"
echo "$DOTFILES_ITEM update=$DOTFILES_UPDATE" >>"$HOME/.t/order"
: >"$HOME/.t/$DOTFILES_ITEM"
