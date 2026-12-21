# shellcheck shell=sh
# Helpers shared by install.sh and by item scripts (items/*/install-*.sh).
#
# POSIX sh only: no arrays, no [[ ]], no pipefail, no {a,b} brace expansion.
# Sourcing this file (it needs DOTFILES_ROOT) only defines functions. It changes nothing on disk.

. "$DOTFILES_ROOT/lib/ui.sh"

log()  { ui_title "$*"; }
info() { ui_msg none "$*"; }
warn() { ui_msg warn "$*"; }
die()  { ui_msg error "$*"; exit 1; }

have()    { command -v "$1" >/dev/null 2>&1; }
dry_run() { [ "${DOTFILES_DRY_RUN:-0}" = 1 ]; }

# run CMD...: run a command, or only print it in a dry run.
run() {
  if dry_run; then
    info "would run: $*"
  else
    info "$*"
    "$@"
  fi
}

# is_interactive: true when a person can answer prompts (the menu, a sudo password).
# install.sh decides once and exports DOTFILES_INTERACTIVE; inside x=$(...) stdout is never a terminal.
is_interactive() {
  [ "${DOTFILES_INTERACTIVE:-0}" = 1 ]
}

# detect_interactive: true when a person is at the terminal. DOTFILES_UNATTENDED=1 or CI forces false.
# Call it directly, never inside $(...): there stdout is a pipe, so it would always be false.
detect_interactive() {
  [ "${DOTFILES_UNATTENDED:-0}" != 1 ] && [ -z "${CI:-}" ] && [ -t 0 ] && [ -t 1 ]
}

# detect_os: prints macos, ubuntu (Ubuntu and its derivatives), debian-untested (Debian: it uses apt
# like Ubuntu, but only Ubuntu is tested), or unsupported:<id>. DOTFILES_OS_RELEASE replaces
# /etc/os-release, for tests.
detect_os() {
  case "$(uname -s)" in
    Darwin) echo macos; return 0 ;;
    Linux) ;;
    *) echo "unsupported:$(uname -s)"; return 0 ;;
  esac
  _os_file=${DOTFILES_OS_RELEASE:-/etc/os-release}
  if [ -r "$_os_file" ]; then
    _os_ids=$(awk -F= '$1 == "ID" || $1 == "ID_LIKE" { gsub(/"/, "", $2); print $2 }' "$_os_file" | tr '\n' ' ')
  else
    _os_ids=unknown
  fi
  case " $_os_ids " in
    *" ubuntu "*) echo ubuntu ;;
    *" debian "*) echo debian-untested ;;
    *) echo "unsupported:${_os_ids%% *}" ;;
  esac
}

# detect_arch: prints arm64 or amd64 (Linux says aarch64 and x86_64; downloads name them differently).
detect_arch() {
  case "$(uname -m)" in
    arm64 | aarch64) echo arm64 ;;
    x86_64 | amd64) echo amd64 ;;
    *) uname -m ;;
  esac
}

# has_gui: true when graphical apps can run. Always on macOS; on Linux when a display is set.
# DOTFILES_GUI=1 says yes anyway, so CI can install graphical items on a headless runner.
has_gui() {
  if [ "${DOTFILES_GUI:-0}" = 1 ]; then return 0; fi
  if [ "${DOTFILES_OS:-}" = macos ]; then return 0; fi
  [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]
}

# can_root: true when commands can run as root: we are root, sudo works without a password,
# or a person is here to type the sudo password.
can_root() {
  if [ "$(id -u)" -eq 0 ]; then return 0; fi
  if ! have sudo; then return 1; fi
  if sudo -n true 2>/dev/null; then return 0; fi
  is_interactive
}

# as_root CMD...: run CMD as root. Check can_root first.
as_root() {
  if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi
}

# apt_missing PKG...: print the packages that are not installed, one per line.
apt_missing() {
  for _am in "$@"; do
    # shellcheck disable=SC2016  # ${Status} is dpkg-query syntax, not a shell variable
    if ! dpkg-query -W -f='${Status}' "$_am" 2>/dev/null | grep -q 'install ok installed'; then
      printf '%s\n' "$_am"
    fi
  done
}

# apt_install PKG...: install the missing Ubuntu packages. With DOTFILES_UPDATE=1 it
# installs all of them, which upgrades the installed ones.
# Returns 3 when root is needed but not available, so the caller can skip instead of fail.
apt_install() {
  if [ "${DOTFILES_UPDATE:-0}" = 1 ]; then
    _ai_want="$*"
  else
    _ai_want=$(apt_missing "$@" | tr '\n' ' ')
  fi
  # shellcheck disable=SC2086  # split the package list into arguments
  set -- $_ai_want
  if [ $# -eq 0 ]; then return 0; fi
  if ! can_root; then
    warn "these apt packages need root or sudo: $*"
    return 3
  fi
  if dry_run; then
    info "would run: apt-get install $*"
    return 0
  fi
  if [ ! -f "${DOTFILES_RUN_DIR:-/nonexistent}/apt-updated" ]; then
    info "apt-get update"
    as_root env DEBIAN_FRONTEND=noninteractive apt-get update -qq || return 1
    if [ -n "${DOTFILES_RUN_DIR:-}" ]; then : >"$DOTFILES_RUN_DIR/apt-updated"; fi
  fi
  info "apt-get install $*"
  as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "$@" >/dev/null || return 1
}

# brew_bin: print the path of the brew command, if Homebrew is installed.
brew_bin() {
  for _bb in "$(command -v brew 2>/dev/null || true)" /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -n "$_bb" ] && [ -x "$_bb" ]; then
      printf '%s\n' "$_bb"
      return 0
    fi
  done
  return 1
}

# brew_env: put Homebrew on PATH for the rest of this run (it may have been installed seconds ago).
brew_env() {
  _be=$(brew_bin) || return 1
  _be_dir=${_be%/*}
  case ":$PATH:" in
    *":$_be_dir:"*) ;;
    *) PATH="$_be_dir:${_be_dir%/bin}/sbin:$PATH"; export PATH ;;
  esac
}

# brew_install [--cask] NAME...: install missing formulae (or casks). With DOTFILES_UPDATE=1 it
# upgrades the installed ones. Tap formulae (user/tap/name) add their tap automatically.
# brew_has formula|cask NAME: Homebrew has NAME (a tap prefix is ignored). Homebrew is asked once
# per run, and brew_install forgets the answer; outside a run it is asked every time.
brew_has() {
  if [ -z "${DOTFILES_RUN_DIR:-}" ]; then
    brew list "--$1" --versions "${2##*/}" >/dev/null 2>&1
    return
  fi
  _bh_f="$DOTFILES_RUN_DIR/brew-$1.list"
  if [ ! -f "$_bh_f" ]; then
    if ! brew list "--$1" -1 >"$_bh_f.new" 2>/dev/null; then
      rm -f "$_bh_f.new"
      return 1
    fi
    mv "$_bh_f.new" "$_bh_f"
  fi
  grep -qx -- "${2##*/}" "$_bh_f"
}

brew_install() {
  _bi_kind=--formula
  if [ "${1:-}" = --cask ]; then
    _bi_kind=--cask
    shift
  fi
  if ! brew_env; then
    warn "Homebrew is not installed"
    return 1
  fi
  if [ -n "${DOTFILES_RUN_DIR:-}" ]; then rm -f "$DOTFILES_RUN_DIR"/brew-*.list; fi
  for _bi in "$@"; do
    if brew list "$_bi_kind" --versions "${_bi##*/}" >/dev/null 2>&1; then
      if [ "${DOTFILES_UPDATE:-0}" = 1 ]; then run brew upgrade "$_bi_kind" "$_bi" || return 1; fi
    else
      if [ "$_bi_kind" = --cask ] && ! brew_trusts_cask "$_bi"; then
        warn "Homebrew does not trust the tap ${_bi%/*} yet, so the cask $_bi was not installed. To trust this one cask: brew trust --cask $_bi, then run this again."
        return 3
      fi
      run brew install "$_bi_kind" "$_bi" || return 1
    fi
  done
}

# brew_trusts_cask NAME: Homebrew 7 will load the cask NAME. It refuses casks from a tap nobody
# trusted (formulae named in full are let through on install). Casks without a tap are official.
brew_trusts_cask() {
  case $1 in */*/*) ;; *) return 0 ;; esac
  _btc=$(brew trust --json=v1 2>/dev/null) || return 0 # an older Homebrew has no trust list
  case $_btc in *"\"$1\""* | *"\"${1%/*}\""*) return 0 ;; esac
  return 1
}

# sha256_of FILE: print the SHA-256 of FILE.
sha256_of() {
  if have sha256sum; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{ print $1 }'
}

# download URL FILE
download() {
  curl -fsSL --retry 3 -o "$2" "$1"
}

# fetch_checked URL SHA256 FILE: download URL to FILE and check its SHA-256. On a mismatch FILE is
# removed. Pin every download this way: a version in the script and the release's checksum.
fetch_checked() {
  ensure_curl || return $?
  if ! download "$1" "$3"; then
    warn "could not download $1"
    return 1
  fi
  if [ "$(sha256_of "$3")" != "$2" ]; then
    rm -f "$3"
    warn "${1##*/} does not match its checksum"
    return 1
  fi
}

# link_bin FILE [NAME]: link FILE into ~/.local/bin under its own name, where items put the tools they
# download, and make sure new shells have ~/.local/bin on PATH (see local_bin_on_path).
# With NAME, the link gets that name (for example fdfind linked as fd).
link_bin() {
  mkdir -p "$HOME/.local/bin"
  ln -sfn "$1" "$HOME/.local/bin/${2:-${1##*/}}"
  local_bin_on_path
}

# local_bin_on_path: add one guarded line to the shell profiles so new shells find ~/.local/bin:
# ~/.profile and ~/.bashrc on Linux (login and non-login shells), ~/.zprofile on macOS. Appends
# only; a profile that already has the line is left alone.
local_bin_on_path() {
  if [ "$DOTFILES_OS" = macos ]; then set -- "$HOME/.zprofile"; else set -- "$HOME/.profile" "$HOME/.bashrc"; fi
  _lb_added=""
  for _lb in "$@"; do
    if [ -f "$_lb" ] && grep -qF "$DOTFILES_PATH_MARK" "$_lb"; then continue; fi
    {
      echo ""
      echo "$DOTFILES_PATH_MARK"
      # shellcheck disable=SC2016  # written to the profile as is, expanded when the shell starts
      echo 'case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH="$HOME/.local/bin:$PATH"; export PATH ;; esac'
    } >>"$_lb"
    _lb_added="$_lb_added ${_lb#"$HOME"/}"
  done
  if [ -n "$_lb_added" ]; then
    # shellcheck disable=SC2088  # the tilde is meant literally, as text for the user
    info "~/.local/bin is now on PATH in new shells (added to:$_lb_added)"
  fi
}
DOTFILES_PATH_MARK="# dotfiles: ~/.local/bin holds the commands its items install"

# ensure_curl: make sure curl exists. Bare Ubuntu images ship without it.
ensure_curl() {
  if have curl; then return 0; fi
  if [ "${DOTFILES_OS:-}" = ubuntu ]; then
    apt_install curl ca-certificates || return $?
  fi
  have curl
}
