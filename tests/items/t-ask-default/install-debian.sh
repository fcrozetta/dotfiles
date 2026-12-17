#!/bin/sh
# Asks a question with a default: unattended runs use the default.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"
name=$(ui_input --default fer "Your name")
mkdir -p "$HOME/.t"
echo "$name" >"$HOME/.t/t-ask-default"
