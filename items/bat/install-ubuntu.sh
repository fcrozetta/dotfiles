#!/bin/sh
# Ubuntu's package installs the command as batcat, because another package already uses the name
# bat. Link it as bat in ~/.local/bin, so it works under its usual name.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

if [ -x /usr/bin/batcat ]; then link_bin /usr/bin/batcat bat; fi
