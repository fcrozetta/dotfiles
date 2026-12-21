#!/bin/sh
# Ubuntu's package installs the command as fdfind, because another package already uses the name
# fd. Link it as fd in ~/.local/bin, so it works under its usual name.
set -eu
. "$DOTFILES_ROOT/lib/common.sh"

if [ -x /usr/bin/fdfind ]; then link_bin /usr/bin/fdfind fd; fi
