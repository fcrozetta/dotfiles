#!/bin/sh
# Asks a question with no default: unattended, ui_input returns 3, so this item is skipped.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"
name=$(ui_input "Your name")
mkdir -p "$HOME/.t"
echo "$name" >"$HOME/.t/t-ask"
