#!/bin/sh
# dotfiles installer: https://github.com/fcrozetta/dotfiles
#
#   ./install.sh                  install this system's default selection, no questions asked
#   ./install.sh menu             interactive menu
#   ./install.sh --help           everything else
#
# On a machine without a clone:
#   sh -c "$(curl -fsSL https://raw.githubusercontent.com/fcrozetta/dotfiles/main/install.sh)" - menu
#
# POSIX sh only, so the same file runs on macOS and on Ubuntu. See AGENTS.md.
set -eu

DOTFILES_REPO=${DOTFILES_REPO:-fcrozetta/dotfiles}
DOTFILES_REF=${DOTFILES_REF:-main}

# The folder this script lives in, when it was run from a file.
dotfiles_self_dir() {
  case $0 in
    */*) _sd=${0%/*} ;;
    *) _sd=. ;;
  esac
  CDPATH='' cd -- "$_sd" 2>/dev/null && pwd
}

# Run as `sh -c "$(curl ...)"` there is no repo next to this script: download the repo
# tarball (no git needed, a brand-new Mac has none) and run the install.sh inside it.
dotfiles_download() {
  _dest=${DOTFILES_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles}
  _url=${DOTFILES_ARCHIVE_URL:-https://codeload.github.com/$DOTFILES_REPO/tar.gz/$DOTFILES_REF}
  for _t in curl tar; do
    if ! command -v "$_t" >/dev/null 2>&1; then
      echo "error: '$_t' is needed to download the dotfiles" >&2
      exit 1
    fi
  done
  if [ -e "$_dest" ] && [ ! -f "$_dest/.dotfiles-download" ]; then
    echo "error: $_dest exists and is not an earlier download, so it was left alone. Set DOTFILES_HOME to another folder." >&2
    exit 1
  fi
  echo "==> Downloading $DOTFILES_REPO ($DOTFILES_REF) to $_dest"
  _tmp="$_dest.partial.$$"
  rm -rf "$_tmp" "$_tmp.tar.gz"
  mkdir -p "$_tmp"
  if ! curl -fsSL --retry 3 -o "$_tmp.tar.gz" "$_url" \
    || ! tar -xzf "$_tmp.tar.gz" -C "$_tmp" --strip-components=1 \
    || [ ! -f "$_tmp/install.sh" ]; then
    rm -rf "$_tmp" "$_tmp.tar.gz"
    echo "error: could not download $_url" >&2
    exit 1
  fi
  rm -f "$_tmp.tar.gz"
  : >"$_tmp/.dotfiles-download"
  rm -rf "$_dest"
  mv "$_tmp" "$_dest"
  exec sh "$_dest/install.sh" "$@"
}

usage() {
  cat <<'EOF'
Usage: install.sh [--dry-run] [COMMAND] [ITEM...]

Commands:
  install           Install this system's default selection (selection-macos.txt or
                    selection-ubuntu.txt). The default command.
                    Unattended: no questions, items already installed are left alone.
  install ITEM...   Install these items and what they require. Installed ones are updated.
  menu              Interactive menu: install items now, or configure the default selection.
  pick              Go straight to "install items on this machine".
  configure         Go straight to "configure the default selection" (needs a git clone).
  list              Show every item and its state on this machine.

Options:
  -m, --menu        The same as the menu command.
  --dry-run         Show what would happen. Changes nothing.
  -h, --help        Show this help.

Nothing is ever uninstalled. Unticking an item only takes it out of the selection.
EOF
}

main() {
  _cmd="" _args="" _menu=""
  while [ $# -gt 0 ]; do
    case $1 in
      --dry-run) DOTFILES_DRY_RUN=1 ;;
      -m | --menu) _menu=1 ;;
      -h | --help | help) usage; exit 0 ;;
      -*) die "unknown option: $1 (see install.sh --help)" ;;
      *) if [ -z "$_cmd" ]; then _cmd=$1; else _args="$_args $1"; fi ;;
    esac
    shift
  done
  if [ -n "$_menu" ]; then
    case ${_cmd:-menu} in
      menu) _cmd=menu ;;
      *) die "--menu opens the menu, so it cannot go with the command $_cmd (see install.sh --help)" ;;
    esac
  fi

  _missing=""
  for _t in awk grep id mktemp tr uname; do
    if ! have "$_t"; then _missing="$_missing $_t"; fi
  done
  if [ -n "$_missing" ]; then die "these commands are needed and missing:$_missing"; fi

  DOTFILES_OS=$(detect_os)
  DOTFILES_ARCH=$(detect_arch)
  case $DOTFILES_OS in
    unsupported:*)
      die "unsupported system (${DOTFILES_OS#unsupported:}). This installer supports macOS and Ubuntu 24.04 or newer. In a dev container, point devcontainer.json at an Ubuntu image."
      ;;
    debian-untested)
      warn "this is Debian, which is not tested (only Ubuntu is). It uses apt like Ubuntu, so the installer goes on."
      DOTFILES_OS=ubuntu
      ;;
  esac
  DOTFILES_ITEMS=${DOTFILES_ITEMS:-$DOTFILES_ROOT/items}
  # The default selections: selection-macos.txt and selection-ubuntu.txt.
  DOTFILES_SELECTION_DIR=${DOTFILES_SELECTION_DIR:-$DOTFILES_ROOT}
  DOTFILES_DRY_RUN=${DOTFILES_DRY_RUN:-0}
  DOTFILES_RUN_DIR=$(mktemp -d)
  # Tools that items put in ~/.local/bin, and Homebrew's, are on PATH for the whole run, so checks
  # and later items find them. DOTFILES_USER_PATH keeps the user's own PATH for the hint in link_bin.
  DOTFILES_USER_PATH=$PATH
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH" ;;
  esac
  if [ "$DOTFILES_OS" = macos ]; then brew_env 2>/dev/null || true; fi
  export PATH DOTFILES_USER_PATH
  if [ -z "${DOTFILES_INTERACTIVE:-}" ]; then
    if detect_interactive; then DOTFILES_INTERACTIVE=1; else DOTFILES_INTERACTIVE=0; fi
  fi
  export DOTFILES_ROOT DOTFILES_OS DOTFILES_ARCH DOTFILES_ITEMS DOTFILES_DRY_RUN DOTFILES_RUN_DIR DOTFILES_INTERACTIVE
  # Read the catalog once, here in the main shell: conf_get runs in $(...) subshells, which would
  # each load it again.
  catalog_load
  trap 'rm -rf "$DOTFILES_RUN_DIR"' EXIT
  trap 'exit 130' INT TERM

  case ${_cmd:-install} in
    install)
      if dry_run; then _how="dry run"; elif is_interactive; then _how=interactive; else _how=unattended; fi
      log "dotfiles: $DOTFILES_OS/$DOTFILES_ARCH, $_how"
      if [ -n "$_args" ]; then
        # shellcheck disable=SC2086  # one name per word
        install_run update $_args
      else
        info "installing the default selection (selection-$DOTFILES_OS.txt)"
        # shellcheck disable=SC2046  # one name per word
        install_run auto $(read_selection)
      fi
      ;;
    menu) cmd_menu ;;
    pick) cmd_pick ;;
    configure) cmd_configure ;;
    list) cmd_list ;;
    *) die "unknown command: $_cmd (see install.sh --help)" ;;
  esac
}

DOTFILES_ROOT=$(dotfiles_self_dir || true)
if [ -z "$DOTFILES_ROOT" ] || [ ! -f "$DOTFILES_ROOT/lib/common.sh" ] || [ ! -d "$DOTFILES_ROOT/items" ]; then
  dotfiles_download "$@"
fi

. "$DOTFILES_ROOT/lib/common.sh"
. "$DOTFILES_ROOT/lib/catalog.sh"
. "$DOTFILES_ROOT/lib/menu.sh"

main "$@"
