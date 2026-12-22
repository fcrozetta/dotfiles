#!/bin/sh
# Test suite. Runs as root inside a bare Ubuntu container:
#
#   docker run --rm -v "$PWD:/src:ro" ubuntu:24.04 sh /src/tests/run.sh
#
# It copies the repo to a scratch folder and runs the installer against the test items in
# tests/items. tests/docker.sh runs it on every supported image. Needs network access.
set -eu

src=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
chmod 755 "$work"
repo=$work/repo
mkdir -p "$repo"
cp -R "$src/." "$repo/"
HOME=$work/home
mkdir -p "$HOME"
export HOME
out=$work/out.txt
pass=0
fail=0

ok() {
  pass=$((pass + 1))
  echo "ok    $*"
}
bad() {
  fail=$((fail + 1))
  echo "FAIL  $*"
  echo "----- output -----"
  cat "$out"
  echo "------------------"
}
# has TEXT DESCRIPTION: the last output contains TEXT
has() {
  if grep -qF -- "$1" "$out"; then ok "$2"; else bad "$2 (expected: $1)"; fi
}
# has_re REGEX DESCRIPTION: the last output has a line matching REGEX (extended)
has_re() {
  if grep -qE -- "$1" "$out"; then ok "$2"; else bad "$2 (expected a line matching: $1)"; fi
}
tab=$(printf '\t')
# status WANT GOT DESCRIPTION
status() {
  if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (exit $2, expected $1)"; fi
}
# inst ARG...: run the installer on the test items; output goes to $out, exit code to $rc
inst() {
  rc=0
  (cd "$repo" && DOTFILES_ITEMS="$repo/tests/items" sh install.sh "$@") >"$out" 2>&1 || rc=$?
}
order() { cat "$HOME/.t/order" 2>/dev/null | tr '\n' ',' || true; }

# shellcheck source=/dev/null
echo "# $(. /etc/os-release && echo "$PRETTY_NAME"), $(uname -m)"

echo "## Unattended, not root, no sudo"
useradd -m tester
rc=0
su tester -s /bin/sh -c "cd '$repo' && DOTFILES_ITEMS='$repo/tests/items' sh install.sh install t-apt" >"$out" 2>&1 || rc=$?
status 0 "$rc" "a skipped item is not a failure"
has "these apt packages need root or sudo: tree" "says which packages need root"
has "t-apt: skipped, see the warning above" "skips the item"
if command -v tree >/dev/null; then bad "tree was installed without root"; else ok "nothing was installed"; fi

echo "## Which systems are accepted (a fake /etc/os-release)"
# os_is ID ID_LIKE: run list as if on that system
os_is() {
  printf 'ID=%s\nID_LIKE="%s"\n' "$1" "$2" >"$work/os-release"
  rc=0
  (cd "$repo" && DOTFILES_OS_RELEASE="$work/os-release" DOTFILES_ITEMS="$repo/tests/items" sh install.sh list) >"$out" 2>&1 || rc=$?
}
os_is linuxmint "ubuntu debian"
status 0 "$rc" "an Ubuntu derivative (Linux Mint)"
if grep -q "not tested" "$out"; then bad "warned about an Ubuntu derivative"; else ok "is accepted without a warning"; fi
os_is debian ""
status 0 "$rc" "Debian"
has "this is Debian, which is not tested" "goes on with a warning"
os_is alpine ""
status 1 "$rc" "Alpine"
has "unsupported system (alpine)" "is refused with a clear message"

echo "## fzf: download, checksum, and curl on a bare image"
if command -v curl >/dev/null; then echo "note: curl was already present"; fi
# libs SCRIPT: run SCRIPT with the libraries loaded, as install.sh would
libs() {
  (cd "$repo" && DOTFILES_ROOT="$repo" sh -c '
    . "$DOTFILES_ROOT/lib/common.sh"
    DOTFILES_OS=ubuntu; DOTFILES_ARCH=$(detect_arch); DOTFILES_RUN_DIR=$(mktemp -d)
    export DOTFILES_ROOT DOTFILES_OS DOTFILES_ARCH DOTFILES_RUN_DIR
    '"$1")
}
rc=0
fzf=$(libs ui_fzf_path 2>"$out") || rc=$?
status 0 "$rc" "ui_fzf_path succeeds"
if [ -n "$fzf" ] && "$fzf" --version 2>&1 | grep -q '^0.76.0'; then ok "fzf 0.76.0 runs"; else bad "fzf does not run: $fzf"; fi
case $fzf in "$HOME/.cache/dotfiles/"*) ok "fzf lives in the cache, outside the repo" ;; *) bad "fzf path: $fzf" ;; esac
if command -v curl >/dev/null; then ok "curl was installed on the way"; else bad "curl missing"; fi

echo "## Widgets with nobody at the terminal"
rc=0
libs 'ui_input --default fer "Your name"' >"$out" 2>&1 || rc=$?
status 0 "$rc" "ui_input with a default"
has "fer" "returns the default"
rc=0
libs 'ui_input "Your name"' >"$out" 2>&1 || rc=$?
status 3 "$rc" "ui_input without a default returns 3"
has 'nobody to answer "Your name"' "and says so"
rc=0
libs 'ui_confirm --default no "Sure?"' >"$out" 2>&1 || rc=$?
status 1 "$rc" "ui_confirm --default no answers no"
rc=0
libs 'ui_pick --default "a b" "A|a" "B|b" "C|c"' >"$out" 2>&1 || rc=$?
status 0 "$rc" "ui_pick with a default"
if [ "$(tr '\n' ' ' <"$out")" = "a b " ]; then ok "returns the default values"; else bad "ui_pick default"; fi
rc=0
libs 'ui_secret "Token"' >"$out" 2>&1 || rc=$?
status 3 "$rc" "ui_secret never answers by itself"
libs 'printf "NAME\tSTATE\nlonger-name\tok\nx\t-\n" | ui_table; ui_box "hello" "a longer line"' >"$out" 2>&1
has "NAME         STATE" "ui_table pads columns"
has "longer-name  ok" "ui_table rows line up"
has "│ hello         │" "ui_box pads lines to the widest"

echo "## Item scripts can ask, and never block"
inst install t-ask t-ask-default
status 0 "$rc" "unattended run with asking items"
has "t-ask: skipped, see the warning above" "a question without a default skips the item"
if [ "$(cat "$HOME/.t/t-ask-default" 2>/dev/null)" = fer ]; then ok "a question with a default uses it"; else bad "t-ask-default"; fi
printf 'Alice\n' >"$work/answers"
rc=0
(cd "$repo" && DOTFILES_ITEMS="$repo/tests/items" DOTFILES_UI_ANSWERS="$work/answers" sh install.sh install t-ask) >"$out" 2>&1 || rc=$?
status 0 "$rc" "interactive run with an asking item"
if [ "$(cat "$HOME/.t/t-ask" 2>/dev/null)" = Alice ]; then ok "the item got the typed answer"; else bad "t-ask answer"; fi

echo "## list"
inst list
status 0 "$rc" "list exits 0"
has_re "^t-mac +macos +n/a +- " "an item for another OS is n/a"
has_re "^t-always +ubuntu +(-|installed)\\* " "an always item is marked"
has_re "^t-top +any +- +t-mid " "the REQUIRES column"

echo "## Dependencies install first"
inst install t-top
status 0 "$rc" "install t-top"
want="t-always update=0,t-base update=0,t-mid update=0,t-top update=0,"
if [ "$(order)" = "$want" ]; then ok "order: always item, then t-base, t-mid, t-top"; else bad "order was: $(order)"; fi

echo "## Unattended default selection, run twice"
mkdir -p "$work/sel"
printf '# test selection\nt-top\nt-apt  # trailing comment\n\n' >"$work/sel/selection-ubuntu.txt"
printf 't-solo\n' >"$work/sel/selection-macos.txt"
rc=0
(cd "$repo" && DOTFILES_ITEMS="$repo/tests/items" DOTFILES_SELECTION_DIR="$work/sel" sh install.sh) >"$out" 2>&1 || rc=$?
status 0 "$rc" "first run"
has "installed: t-apt" "installs the missing item"
has "default selection (selection-ubuntu.txt)" "reads this system's selection file"
if grep -q "t-solo" "$out"; then bad "installed from the macOS selection"; else ok "the macOS selection is left out"; fi
if command -v tree >/dev/null; then ok "apt package installed as root"; else bad "tree missing"; fi
before=$(order)
rc=0
(cd "$repo" && DOTFILES_ITEMS="$repo/tests/items" DOTFILES_SELECTION_DIR="$work/sel" sh install.sh) >"$out" 2>&1 || rc=$?
status 0 "$rc" "second run"
has "already installed: t-always t-base t-mid t-top t-apt" "second run finds everything installed"
if [ "$(order)" = "$before" ]; then ok "second run ran no install scripts"; else bad "scripts ran again: $(order)"; fi

echo "## Naming an installed item updates it, and only it"
inst install t-base
status 0 "$rc" "install t-base"
has "updated: t-base" "reports the update"
case $(order) in *"t-base update=1,") ok "t-base ran with DOTFILES_UPDATE=1" ;; *) bad "order was: $(order)" ;; esac
has "t-always: already installed" "the always item is not updated"

echo "## Skips and failures"
inst install t-gui t-mac t-needs-mac t-fail t-after-fail bogus
status 1 "$rc" "a failed item makes the run exit 1"
has "unknown item, skipped: bogus" "unknown name"
has "t-gui: skipped, needs a graphical desktop" "needs=gui on a headless machine"
has "t-mac: skipped, only for macos" "item for another OS"
has "t-needs-mac: skipped, it needs t-mac, which is not installed" "requirement for another OS"
has "t-fail failed (exit 1)" "failing script"
has "t-after-fail: skipped, it needs t-fail, which is not installed" "item after a failed requirement"

echo "## Dependency cycle"
rc=0
(cd "$repo" && DOTFILES_ITEMS="$repo/tests/items-cycle" sh install.sh install c-a) >"$out" 2>&1 || rc=$?
status 1 "$rc" "a cycle stops the run"
has "dependency cycle involving c-a" "names the cycle"

echo "## Dry run"
inst --dry-run install t-dry
status 0 "$rc" "dry run exits 0"
has "would run: apt-get install bc" "shows the apt step"
has "would run: tests/items/t-dry/install-ubuntu.sh" "shows the script"
if command -v bc >/dev/null || [ -f "$HOME/.t/t-dry" ]; then bad "dry run changed something"; else ok "nothing changed"; fi

echo "## Unattended, not root, passwordless sudo (how Codespaces and dev containers run)"
env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends sudo >/dev/null 2>&1
useradd -m sudoer
echo 'sudoer ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/sudoer
rc=0
su sudoer -s /bin/sh -c "cd '$repo' && DOTFILES_ITEMS='$repo/tests/items' sh install.sh install t-sudo" >"$out" 2>&1 || rc=$?
status 0 "$rc" "installs through sudo"
has "installed: t-always t-sudo" "reports it"
if command -v jq >/dev/null; then ok "the apt package is there"; else bad "jq missing"; fi

echo "## Menu: install items on this machine (answers from a file)"
printf 'pick\nt-solo\nyes\n' >"$work/answers"
: >"$work/ui.log"
rc=0
(cd "$repo" && DOTFILES_ITEMS="$repo/tests/items" DOTFILES_UI_ANSWERS="$work/answers" \
  DOTFILES_UI_LOG="$work/ui.log" sh install.sh menu) >"$out" 2>&1 || rc=$?
status 0 "$rc" "menu, then pick"
has "installed: t-solo" "installs the picked item"
if grep -q "^t-base$tab.*\[installed\]" "$work/ui.log"; then ok "installed items are labelled"; else bad "no [installed] label"; fi
if grep -q "^SKIP: .*t-base" "$work/ui.log"; then ok "installed items are never ticked automatically"; else bad "skip list"; fi
if grep -q "^t-gui$tab" "$work/ui.log"; then bad "offered an item that does not fit"; else ok "items that do not fit are not offered"; fi
if grep -q "^t-always$tab" "$work/ui.log"; then bad "offered an always item"; else ok "always items are not offered"; fi
printf '\n' >"$work/answers"
rc=0
(cd "$repo" && DOTFILES_ITEMS="$repo/tests/items" DOTFILES_UI_ANSWERS="$work/answers" sh install.sh pick) >"$out" 2>&1 || rc=$?
status 0 "$rc" "pick with nothing ticked"
has "t-always: already installed" "still runs the always items (Homebrew on macOS)"
printf 't-dry\nno\n' >"$work/answers"
rc=0
(cd "$repo" && DOTFILES_ITEMS="$repo/tests/items" DOTFILES_UI_ANSWERS="$work/answers" sh install.sh pick) >"$out" 2>&1 || rc=$?
status 0 "$rc" "pick, then answer no"
if [ -f "$HOME/.t/t-dry" ]; then bad "installed after answering no"; else ok "answering no installs nothing"; fi
printf '<cancel>\n' >"$work/answers"
rc=0
(cd "$repo" && DOTFILES_ITEMS="$repo/tests/items" DOTFILES_UI_ANSWERS="$work/answers" sh install.sh pick) >"$out" 2>&1 || rc=$?
status 0 "$rc" "Esc in the menu leaves quietly"

echo "## Menu: configure the default selections (answers from a file)"
mkdir -p "$work/cfg"
printf '# old\nt-top\n' >"$work/cfg/selection-ubuntu.txt"
printf 'macos: t-mac t-base ubuntu: t-base t-gui t-mac\n' >"$work/answers"
: >"$work/ui.log"
mkdir -p "$repo/.git"
rc=0
(cd "$repo" && DOTFILES_ITEMS="$repo/tests/items" DOTFILES_SELECTION_DIR="$work/cfg" DOTFILES_UI_ANSWERS="$work/answers" \
  DOTFILES_UI_LOG="$work/ui.log" sh install.sh configure) >"$out" 2>&1 || rc=$?
status 0 "$rc" "configure"
if grep -q '^SELECTED ubuntu: t-top' "$work/ui.log"; then ok "the current selection is pre-ticked"; else bad "no pre-tick: $(grep SELECTED "$work/ui.log")"; fi
if [ "$(grep -v '^#' "$work/cfg/selection-macos.txt" | tr '\n' ' ')" = "t-mac t-base " ]; then ok "selection-macos.txt written"; else bad "macos: $(cat "$work/cfg/selection-macos.txt")"; fi
if [ "$(grep -v '^#' "$work/cfg/selection-ubuntu.txt" | tr '\n' ' ')" = "t-base t-gui " ]; then
  ok "selection-ubuntu.txt rewritten, without the macOS-only item"
else
  bad "ubuntu: $(cat "$work/cfg/selection-ubuntu.txt")"
fi
cp -R "$repo" "$work/no-git"
rm -rf "$work/no-git/.git"
rc=0
(cd "$work/no-git" && DOTFILES_UI_ANSWERS="$work/answers" sh install.sh configure) >"$out" 2>&1 || rc=$?
status 1 "$rc" "configure refuses a copy that is not a git clone"
has "not a git clone" "says why"
printf 'macos: @editor neovim ubuntu: neovim\n' >"$work/answers"
: >"$work/ui.log"
mkdir -p "$work/cfg2"
rc=0
(cd "$repo" && DOTFILES_SELECTION_DIR="$work/cfg2" DOTFILES_UI_ANSWERS="$work/answers" \
  DOTFILES_UI_LOG="$work/ui.log" sh install.sh configure) >"$out" 2>&1 || rc=$?
status 0 "$rc" "configure with the real catalog"
if grep -q "^@editor$tab▾ editor\$" "$work/ui.log"; then ok "each category has its own row"; else bad "no category row: $(head -4 "$work/ui.log")"; fi
if grep -q "^lazyvim$tab  ├ lazyvim " "$work/ui.log" && grep -q "^neovim-config$tab  └ neovim-config " "$work/ui.log"; then
  ok "its items sit under it as a tree"
else
  bad "no tree: $(head -6 "$work/ui.log")"
fi
if [ "$(grep -v '^#' "$work/cfg2/selection-macos.txt" | tr '\n' ' ')" = "neovim " ]; then ok "a category row is never saved as an item"; else bad "cfg2: $(cat "$work/cfg2/selection-macos.txt")"; fi

echo "## Real fzf in a pseudo-terminal"
# pty SCRIPT KEY...: run SCRIPT (with the libraries loaded, interactive) in a pseudo-terminal and
# type each KEY (printf %b escapes), with a pause before each.
pty() {
  _pty_script=$1
  shift
  cat >"$work/pty.sh" <<EOF
DOTFILES_ROOT="$repo"; export DOTFILES_ROOT
. "\$DOTFILES_ROOT/lib/common.sh"
DOTFILES_OS=ubuntu; DOTFILES_ARCH=\$(detect_arch); DOTFILES_INTERACTIVE=1
export DOTFILES_OS DOTFILES_ARCH DOTFILES_INTERACTIVE
rc=0
$_pty_script >"$work/pty.out" || rc=\$?
echo "rc=\$rc" >>"$work/pty.out"
EOF
  : >"$work/pty.out"
  {
    sleep 2
    for _k in "$@"; do
      printf '%b' "$_k"
      sleep 0.5
    done
    sleep 1
  } | TERM=xterm-256color script -qec "sh $work/pty.sh" "$work/pty.ts" >/dev/null 2>&1 || true
  sort "$work/pty.out" | tr '\n' ' '
}
printf 't-top t-mid\nt-mid t-base\nt-base\nt-solo\n' >"$work/deps"
pick="ui_pick --deps $work/deps t-top t-mid t-base t-solo"
for key in x ' ' '\t'; do
  got=$(pty "$pick" "$key" '\r')
  if [ "$got" = "rc=0 t-base t-mid t-top " ]; then ok "key [$key] ticks t-top and what it needs"; else bad "key [$key]: $got"; fi
done
got=$(pty "$pick" '\r')
if [ "$got" = "rc=0 " ]; then ok "enter with nothing ticked returns nothing"; else bad "empty enter: $got"; fi
got=$(pty "$pick" x '\016' x '\r')
if [ "$got" = "rc=0 t-base t-mid t-top " ]; then ok "unticking a needed item is undone"; else bad "untick: $got"; fi
got=$(pty "$pick" x '\016' '\016' '\016' x '\020' '\020' '\020' x '\r')
if [ "$got" = "rc=0 t-solo " ]; then ok "unticking an item unticks what it needed"; else bad "untick deps: $got"; fi
got=$(pty "$pick" '\016' x '\020' x x '\r')
if [ "$got" = "rc=0 t-base t-mid " ]; then ok "a dependency ticked by hand stays ticked"; else bad "hand-ticked dep: $got"; fi
got=$(pty "ui_pick --deps $work/deps --selected 't-top t-mid t-base' t-top t-mid t-base t-solo" x '\r')
if [ "$got" = "rc=0 " ]; then ok "a saved selection unticks its dependencies too"; else bad "saved untick: $got"; fi
got=$(pty "ui_pick --deps $work/deps --skip t-base t-top t-mid t-base t-solo" x '\r')
if [ "$got" = "rc=0 t-mid t-top " ]; then ok "--skip items are not ticked automatically"; else bad "skip: $got"; fi
got=$(pty "ui_pick --selected t-solo t-top t-solo" '\r')
if [ "$got" = "rc=0 t-solo " ]; then ok "--selected items start ticked"; else bad "selected: $got"; fi
# A category row (@g) over t-a and t-b; t-a needs t-x, and t-y (outside the category) needs t-b.
printf 't-y t-b\nt-x\nt-a t-x\nt-b\n' >"$work/gdeps"
printf '@g t-a t-b\n' >"$work/groups"
gitems="t-y t-x 'g|@g' 't-a|t-a' 't-b|t-b'"
gpick="ui_pick --deps $work/gdeps --groups $work/groups $gitems"
got=$(pty "$gpick" '\016' '\016' x '\r')
if [ "$got" = "rc=0 t-a t-b t-x " ]; then ok "ticking a category ticks its items and what they need"; else bad "category tick: $got"; fi
got=$(pty "$gpick" '\016' '\016' x '\016' '\016' x '\r')
if [ "$got" = "rc=0 t-a t-x " ]; then ok "then one item can be unticked"; else bad "category untick one: $got"; fi
got=$(pty "$gpick" '\016' '\016' x x '\r')
if [ "$got" = "rc=0 " ]; then ok "unticking the category unticks its items"; else bad "category untick: $got"; fi
got=$(pty "$gpick" '\016' '\016' '\016' x '\016' x '\020' '\020' x '\r')
if [ "$got" = "rc=0 " ]; then ok "a category shows ticked once all its items are"; else bad "category sync: $got"; fi
got=$(pty "$gpick" x '\016' '\016' x x '\r')
if [ "$got" = "rc=0 t-b t-y " ]; then ok "unticking a category keeps an item that something else needs"; else bad "category keep: $got"; fi
got=$(pty "ui_pick --deps $work/gdeps --groups $work/groups --skip t-b $gitems" '\016' '\016' x '\r')
if [ "$got" = "rc=0 t-a t-x " ]; then ok "a category does not tick installed (--skip) items"; else bad "category skip: $got"; fi
# One screen, a mark per system (configure): m ticks for macOS, l for Linux.
mkdir -p "$work/os"
printf 't-top\nt-mid\nt-base\nt-mac\n' >"$work/os/offer-macos"
printf 't-top\nt-mid\nt-base\n' >"$work/os/offer-ubuntu"
printf 't-top t-mid\nt-mid t-base\nt-base\nt-mac\n' >"$work/os/deps-macos"
cp "$work/os/deps-macos" "$work/os/deps-ubuntu"
: >"$work/os/sel-macos"
: >"$work/os/sel-ubuntu"
ospick="ui_pick_os --dir $work/os t-top t-mid t-base t-mac"
got=$(pty "$ospick" m l '\r')
if [ "$got" = "macos t-base macos t-mid macos t-top rc=0 ubuntu t-base ubuntu t-mid ubuntu t-top " ]; then
  ok "m and l tick an item and what it needs, for each system"
else
  bad "m l: $got"
fi
got=$(pty "$ospick" '\016' '\016' '\016' l m '\r')
if [ "$got" = "macos t-mac rc=0 " ]; then ok "a system that cannot have the item ignores its key"; else bad "not offered: $got"; fi
got=$(pty "$ospick" m '\016' m '\r')
if [ "$got" = "macos t-base macos t-mid macos t-top rc=0 " ]; then ok "unticking an item another needs is undone, per system"; else bad "os untick needed: $got"; fi
got=$(pty "$ospick" m m '\r')
if [ "$got" = "rc=0 " ]; then ok "unticking unticks what it needed, per system"; else bad "os untick: $got"; fi
# Typed with no pauses; the extra Esc ends the test if a key was dropped, instead of hanging.
got=$(pty "$ospick" 'm\016m\016l\r' '\033')
if [ "$got" = "macos t-base macos t-mid macos t-top rc=0 ubuntu t-base " ]; then ok "keys typed fast all land"; else bad "fast keys: $got"; fi
got=$(pty "$ospick" m '\033')
if [ "$got" = "rc=3 " ]; then ok "Esc on the one-screen menu returns 3 and nothing"; else bad "os esc: $got"; fi
mkdir -p "$work/osg"
cp "$work/os/"* "$work/osg/"
printf '@g t-top t-mac\n' >"$work/osg/groups"
osgpick="ui_pick_os --dir $work/osg 'g|@g' t-top t-mac t-mid t-base"
got=$(pty "$osgpick" l m '\r')
want="macos t-base macos t-mac macos t-mid macos t-top rc=0 ubuntu t-base ubuntu t-mid ubuntu t-top "
if [ "$got" = "$want" ]; then ok "a category row ticks the items each system can have"; else bad "os category: $got"; fi
got=$(pty "$osgpick" m m '\r')
if [ "$got" = "rc=0 " ]; then ok "a category row unticks them again"; else bad "os category untick: $got"; fi
mkdir -p "$work/osp"
cp "$work/os/"* "$work/osp/"
printf 't-top\nt-mid\nt-base\n' >"$work/osp/sel-macos"
got=$(pty "ui_pick_os --dir $work/osp t-top t-mid t-base t-mac" m '\r')
if [ "$got" = "rc=0 " ]; then ok "a saved selection opens ticked, its dependencies as auto"; else bad "os preselect: $got"; fi

echo "## One-screen marks and icons"
mkdir -p "$work/render"
cp "$work/osg/"* "$work/render/"
printf 't-top\n' >"$work/render/sel-macos"
printf '@g\tg\nt-top\tt-top\nt-mac\tt-mac\n' >"$work/render/list"
echo letters >"$work/render/icons"
esc=$(printf '\033')
UI_PICK_DIR="$work/render" sh "$repo/lib/ui-helper.sh" render | sed "s/$esc\[[0-9;]*m//g" >"$work/render/out"
if [ "$(cat "$work/render/out")" = "$(printf '@g\t. .  g\nt-top\tM .  t-top\nt-mac\t.    t-mac')" ]; then
  ok "rows show a mark per system: ticked, not ticked, or blank where it cannot be had"
else
  bad "render: $(cat -A "$work/render/out" 2>/dev/null || cat "$work/render/out")"
fi
mkdir -p "$work/kitty/fonts"
: >"$work/kitty/fonts/SymbolsNerdFontMono-Regular.ttf"
# shellcheck disable=SC2016  # expanded by the inner sh
icons() {
  env "$@" sh -c '. "$DOTFILES_ROOT/lib/common.sh"; ui_icons' 2>&1
}
export DOTFILES_ROOT="$repo"
if [ "$(icons DOTFILES_ICONS=letters KITTY_INSTALLATION_DIR="$work/kitty")" = letters ]; then ok "DOTFILES_ICONS decides"; else bad "override"; fi
if [ "$(icons DOTFILES_ICONS= TERM=xterm-kitty KITTY_INSTALLATION_DIR="$work/kitty" LC_ALL= LC_CTYPE= LANG=C)" = nerd ]; then ok "kitty with its builtin Nerd Font: glyphs"; else bad "kitty: $(icons TERM=xterm-kitty KITTY_INSTALLATION_DIR="$work/kitty")"; fi
if [ "$(icons DOTFILES_ICONS= TERM=xterm-256color KITTY_INSTALLATION_DIR="$work/kitty" LC_ALL= LC_CTYPE= LANG=C)" = letters ]; then
  ok "another terminal started from kitty does not get glyphs"
else
  bad "inherited kitty variables"
fi
if [ "$(icons DOTFILES_ICONS= KITTY_INSTALLATION_DIR= LC_ALL= LC_CTYPE= LANG=C.UTF-8)" = emoji ]; then ok "a UTF-8 locale: emoji"; else bad "emoji"; fi
if [ "$(icons DOTFILES_ICONS= KITTY_INSTALLATION_DIR= LC_ALL= LC_CTYPE= LANG=C)" = letters ]; then ok "otherwise: letters"; else bad "letters"; fi

got=$(pty 'ui_input "Your name"' 'hello' '\r')
if [ "$got" = "hello rc=0 " ]; then ok "ui_input returns what was typed"; else bad "input: $got"; fi
got=$(pty 'ui_input --default fer "Your name"' '\r')
if [ "$got" = "fer rc=0 " ]; then ok "ui_input returns the default on enter"; else bad "input default: $got"; fi
got=$(pty 'ui_confirm --default no "Sure?"' '\r')
if [ "$got" = "rc=1 " ]; then ok "ui_confirm starts on the default"; else bad "confirm: $got"; fi
got=$(pty 'ui_choose A B' '\033')
if [ "$got" = "rc=3 " ]; then ok "Esc returns 3"; else bad "esc: $got"; fi
got=$(pty 'ui_secret "Token"' 's3cret' '\r')
if [ "$got" = "rc=0 s3cret " ]; then ok "ui_secret returns what was typed"; else bad "secret: $got"; fi
if grep -q s3cret "$work/pty.ts"; then bad "ui_secret showed the typed text"; else ok "ui_secret does not show the typed text"; fi

echo "## Real fzf: the whole pick menu, as a person would use it"
# p-app needs p-lib (not installed) and p-done (installed: its check is "true").
mkdir -p "$work/menu-items"
for spec in "p-app|p-lib p-done" "p-lib|" "p-done|"; do
  name=${spec%%|*}
  mkdir -p "$work/menu-items/$name"
  # shellcheck disable=SC2016  # $HOME is written to the file, not expanded here
  printf 'description=Menu test %s\nrequires=%s\ncheck=[ -f "$HOME/.t/%s" ]\n' "$name" "${spec#*|}" "$name" \
    >"$work/menu-items/$name/item.conf"
  # shellcheck disable=SC2016
  printf '#!/bin/sh\nexec sh "$DOTFILES_ROOT/tests/mark.sh"\n' >"$work/menu-items/$name/install-ubuntu.sh"
done
printf 'check=true\n' >>"$work/menu-items/p-done/item.conf"
: >"$work/menu.ts"
esc=$(printf '\033')
R='\033[1;1R'
# seen PATTERN N: wait (up to 20 s) until the screen so far shows PATTERN at least N times.
# Slow runners make fixed pauses a guess, so this test types only once the screen is ready.
seen() {
  _w=0
  while [ "$(grep -ao -- "$1" "$work/menu.ts" | wc -l)" -lt "$2" ] && [ "$_w" -lt 40 ]; do
    sleep 0.5
    _w=$((_w + 1))
  done
}
{
  # Each fzf asks the terminal twice where the cursor is (ESC[6n) before it draws; $R answers.
  # Pick: down to p-done (its note shows), back up, tick p-app, submit.
  seen "$esc\[6n" 2
  printf '%b' "$R$R"
  seen "needs:" 1
  for key in '\016' '\020' x '\r'; do
    printf '%b' "$key"
    sleep 0.5
  done
  # Then Enter on "Yes" once the Yes/No menu is drawn, and wait for the install to finish.
  seen "$esc\[6n" 4
  printf '%b' "$R$R"
  seen "Install now?" 1
  printf '\r'
  seen "Summary" 1
  sleep 1
} | (cd "$repo" && DOTFILES_ITEMS="$work/menu-items" CI='' TERM=xterm-256color \
  script -qfec "stty rows 30 cols 100; sh install.sh pick" "$work/menu.ts") >/dev/null 2>&1 || true
if [ -f "$HOME/.t/p-app" ] && [ -f "$HOME/.t/p-lib" ]; then ok "ticking p-app installed it and p-lib"; else bad "menu install: $(ls "$HOME/.t")"; fi
if [ -f "$HOME/.t/p-done" ]; then bad "the installed dependency was re-run"; else ok "the installed dependency was left alone"; fi
if grep -q "needs:     p-lib → p-done" "$work/menu.ts" || grep -q "needs:     p-done → p-lib" "$work/menu.ts"; then ok "the preview shows the dependency chain"; else bad "no preview"; fi
if grep -q "installed: ticking it updates it" "$work/menu.ts"; then ok "the installed note is shown"; else bad "no installed note"; fi
if grep -q "Install now?" "$work/menu.ts"; then ok "the plan asks before installing"; else bad "no confirmation"; fi
rc=0
(cd "$repo" && DOTFILES_ITEMS="$work/menu-items" CI='' sh install.sh menu </dev/null) >"$out" 2>&1 || rc=$?
status 1 "$rc" "the menu without a terminal"
has "the menu needs a terminal" "says so"
for flag in --menu -m; do
  rc=0
  (cd "$repo" && DOTFILES_ITEMS="$work/menu-items" CI='' sh install.sh "$flag" </dev/null) >"$out" 2>&1 || rc=$?
  status 1 "$rc" "$flag without a terminal"
  has "the menu needs a terminal" "$flag opens the menu"
done
rc=0
(cd "$repo" && sh install.sh -m list) >"$out" 2>&1 || rc=$?
status 1 "$rc" "-m with another command"
has "cannot go with the command list" "says why"

echo "## Real items: neovim and lazyvim (downloads Neovim, tree-sitter and LazyVim's plugins)"
# real ARG...: run the installer on the real catalog
real() {
  rc=0
  (cd "$repo" && sh install.sh "$@") >"$out" 2>&1 || rc=$?
}
real install lazyvim
status 0 "$rc" "install lazyvim"
has "installed: neovim lazyvim" "installs neovim first"
has "is now on PATH in new shells (added to: .profile .bashrc)" "puts ~/.local/bin on PATH in the profiles"
got=$(env -i HOME="$HOME" PATH=/usr/bin:/bin sh -lc 'command -v nvim' 2>/dev/null || true)
if [ "$got" = "$HOME/.local/bin/nvim" ]; then ok "a new login shell finds nvim"; else bad "login shell: $got"; fi
got=$(env -i HOME="$HOME" PATH=/usr/bin:/bin bash -ic 'command -v nvim' 2>/dev/null || true)
if [ "$got" = "$HOME/.local/bin/nvim" ]; then ok "a new bash terminal finds nvim"; else bad "bash: $got"; fi
got=$("$HOME/.local/bin/nvim" --version 2>&1 | head -1)
if [ "$got" = "NVIM v0.13.0" ]; then ok "Neovim 0.13.0 runs"; else bad "nvim: $got"; fi
got=$("$HOME/.local/bin/tree-sitter" --version 2>&1 || true)
case $got in *0.27.3*) ok "tree-sitter 0.27.3 runs" ;; *) bad "tree-sitter: $got" ;; esac
if command -v cc >/dev/null; then ok "a C compiler is installed"; else bad "no cc"; fi
if [ -f "$HOME/.config/nvim/init.lua" ] && [ ! -e "$HOME/.config/nvim/.git" ]; then
  ok "LazyVim's starter is in place, without its git history"
else
  bad "starter: $(ls -a "$HOME/.config/nvim" 2>&1)"
fi
real list
has_re "^lazyvim +any +installed +neovim " "list shows lazyvim installed"
has_re "^neovim-config +macos +n/a " "neovim-config is for macOS only"

echo '-- marker' >>"$HOME/.config/nvim/init.lua"
real install lazyvim
status 0 "$rc" "update lazyvim"
has "kept the existing" "says it kept the config"
if grep -q -- '-- marker' "$HOME/.config/nvim/init.lua"; then ok "an update keeps the config"; else bad "config replaced"; fi
if ls -d "$HOME"/.config/nvim.* >/dev/null 2>&1; then bad "an update made a backup"; else ok "and makes no backup"; fi
if [ "$(grep -c 'dotfiles: ~/.local/bin' "$HOME/.profile")" = 1 ] && [ "$(grep -c 'dotfiles: ~/.local/bin' "$HOME/.bashrc")" = 1 ]; then
  ok "the PATH line is added once"
else
  bad "PATH line count: $(grep -c 'dotfiles: ~/.local/bin' "$HOME/.profile" "$HOME/.bashrc")"
fi

h2=$work/home2
mkdir -p "$h2/.config/nvim" "$h2/.local/bin"
echo '-- mine' >"$h2/.config/nvim/init.lua"
ln -s "$HOME/.local/bin/nvim" "$HOME/.local/bin/tree-sitter" "$h2/.local/bin/"
ln -s "$HOME/.local/opt" "$h2/.local/opt"
rc=0
(cd "$repo" && HOME=$h2 sh install.sh install lazyvim) >"$out" 2>&1 || rc=$?
status 0 "$rc" "lazyvim where a config already exists"
if [ "$(cat "$h2/.config/nvim/init.lua")" = "-- mine" ]; then ok "someone's own config is left alone"; else bad "own config changed"; fi

# LazyVim really starts on this Neovim: plugins sync, and a Treesitter parser compiles.
start=$(date +%s)
rc=0
PATH="$HOME/.local/bin:$PATH" timeout 600 nvim --headless "+Lazy! sync" +qa >"$out" 2>&1 || rc=$?
status 0 "$rc" "nvim --headless +Lazy! sync"
if [ -d "$HOME/.local/share/nvim/lazy/LazyVim" ]; then ok "LazyVim's plugins are installed"; else bad "no LazyVim plugin"; fi
# The parser is built in a clean Neovim with only nvim-treesitter loaded, and its own data and
# cache folders: LazyVim starts installing its parsers at startup and goes on in the background after
# nvim quits, so sharing its folders makes two installs collide.
rc=0
PATH="$HOME/.local/bin:$PATH" XDG_DATA_HOME="$work/ts-data" XDG_CACHE_HOME="$work/ts-cache" \
  timeout 300 nvim --headless --clean --cmd "set rtp^=$HOME/.local/share/nvim/lazy/nvim-treesitter" \
  -c "lua require('nvim-treesitter').install({ 'lua' }):wait(300000)" -c qa >"$out" 2>&1 || rc=$?
if [ -f "$work/ts-data/nvim/site/parser/lua.so" ]; then ok "a Treesitter parser compiles"; else bad "no lua parser (exit $rc)"; fi
echo "note: LazyVim start and parser took $(($(date +%s) - start)) s"

echo "## Real item: kitty, a graphical app on a headless machine"
real install kitty
status 0 "$rc" "install kitty with no display"
has "kitty: skipped, needs a graphical desktop" "kitty is skipped without a display"
rc=0
(cd "$repo" && DOTFILES_GUI=1 sh install.sh install kitty) >"$out" 2>&1 || rc=$?
status 0 "$rc" "DOTFILES_GUI=1 installs it anyway (how CI tests graphical items)"
for cmd in kitty kitten; do
  got=$("$HOME/.local/bin/$cmd" --version 2>&1 || true)
  case $got in *0.51.1*) ok "$cmd 0.51.1 runs with no display" ;; *) bad "$cmd --version: $got" ;; esac
done
apps="$HOME/.local/share/applications"
if grep -qx "Exec=$HOME/.local/bin/kitty" "$apps/kitty.desktop" 2>/dev/null; then
  ok "the app menu entry runs ~/.local/bin/kitty"
else
  bad "kitty.desktop: $(grep '^Exec' "$apps/kitty.desktop" 2>&1)"
fi
if [ -f "$HOME/.local/share/icons/hicolor/256x256/apps/kitty.png" ]; then ok "its icon is installed"; else bad "no kitty icon"; fi
echo "# my own entry" >>"$apps/kitty.desktop"
rc=0
(cd "$repo" && DOTFILES_GUI=1 sh install.sh install kitty) >"$out" 2>&1 || rc=$?
status 0 "$rc" "update kitty"
if grep -q "^# my own entry" "$apps/kitty.desktop"; then ok "an existing kitty.desktop is kept"; else bad "kitty.desktop was replaced"; fi
real list
has_re "^kitty +any +n/a " "list shows kitty as n/a with no display"
rc=0
(cd "$repo" && DOTFILES_GUI=1 sh install.sh list) >"$out" 2>&1 || rc=$?
has_re "^kitty +any +installed" "and as installed with DOTFILES_GUI=1"
real install kitty-config
has "kitty-config: skipped, only for macos" "kitty-config is macOS only"

echo "## Real item: fira-code (apt, and a pinned download of the Nerd Font)"
rc=0
(cd "$repo" && DOTFILES_GUI=1 sh install.sh install fira-code) >"$out" 2>&1 || rc=$?
status 0 "$rc" "install fira-code"
if find /usr/share/fonts -name 'FiraCode-*' | grep -q .; then ok "Fira Code comes from apt"; else bad "no Fira Code under /usr/share/fonts"; fi
nf="$HOME/.local/share/fonts/FiraCodeNerdFont"
if [ -f "$nf/FiraCodeNerdFontMono-Regular.ttf" ]; then ok "FiraCode Nerd Font Mono is installed"; else bad "nerd font: $(find "$nf" -maxdepth 1 2>&1 | head -5)"; fi
rc=0
(cd "$repo" && DOTFILES_GUI=1 sh install.sh install fira-code) >"$out" 2>&1 || rc=$?
status 0 "$rc" "update fira-code"
if grep -q "downloading FiraCode Nerd Font" "$out"; then bad "downloaded the same font again"; else ok "the same version is not downloaded again"; fi
rc=0
(cd "$repo" && DOTFILES_GUI=1 sh install.sh list) >"$out" 2>&1 || rc=$?
has_re "^fira-code +any +installed" "list shows fira-code installed"

echo "## Real items: fd and bat (Ubuntu's packages call them fdfind and batcat)"
rc=0
(cd "$repo" && sh install.sh install fd bat) >"$out" 2>&1 || rc=$?
status 0 "$rc" "install fd and bat"
for t in fd bat; do
  if "$HOME/.local/bin/$t" --version >/dev/null 2>&1; then ok "$t runs under its usual name"; else bad "$t: $(ls -l "$HOME/.local/bin/$t" 2>&1)"; fi
done
rc=0
(cd "$repo" && sh install.sh list) >"$out" 2>&1 || rc=$?
has_re "^fd +any +installed" "list shows fd installed"
has_re "^bat +any +installed" "list shows bat installed"
has_re "^glab +macos +n/a" "a macOS-only tool is n/a on Ubuntu"

echo "## Real item: yq (mikefarah's release, not apt's yq)"
rc=0
(cd "$repo" && sh install.sh install yq) >"$out" 2>&1 || rc=$?
status 0 "$rc" "install yq"
if printf 'a:\n  b: 1\n' | "$HOME/.local/bin/yq" '.a.b' | grep -qx 1; then ok "yq reads YAML"; else bad "yq: $("$HOME/.local/bin/yq" --version 2>&1)"; fi
rc=0
(cd "$repo" && sh install.sh list) >"$out" 2>&1 || rc=$?
has_re "^yq +any +installed" "list shows yq installed"

echo "## Real item: helix (its release, with the runtime next to hx)"
rc=0
(cd "$repo" && sh install.sh install helix) >"$out" 2>&1 || rc=$?
status 0 "$rc" "install helix"
if "$HOME/.local/bin/hx" --version 2>&1 | grep -q '^helix 25.07.1'; then ok "hx runs"; else bad "hx: $("$HOME/.local/bin/hx" --version 2>&1)"; fi
if [ -d "$HOME/.local/opt/helix-25.07.1/runtime/themes" ]; then ok "the runtime is next to hx"; else bad "no runtime: $(ls "$HOME/.local/opt/helix-25.07.1" 2>&1)"; fi
if "$HOME/.local/bin/hx" --health 2>&1 | grep -qF "$HOME/.local/opt/helix-25.07.1/runtime"; then
  ok "Helix finds its runtime through the link"
else
  bad "hx --health: $("$HOME/.local/bin/hx" --health 2>&1 | head -8)"
fi

echo "## Real items: uv and lazygit (their releases) and git (apt)"
rc=0
(cd "$repo" && sh install.sh install uv lazygit git) >"$out" 2>&1 || rc=$?
status 0 "$rc" "install uv, lazygit and git"
if "$HOME/.local/bin/uv" --version 2>&1 | grep -q '^uv 0.14.0'; then ok "uv runs"; else bad "uv: $("$HOME/.local/bin/uv" --version 2>&1)"; fi
if "$HOME/.local/bin/uvx" --version 2>&1 | grep -q '^uvx 0.14.0'; then ok "uvx runs"; else bad "uvx: $("$HOME/.local/bin/uvx" --version 2>&1)"; fi
if "$HOME/.local/bin/lazygit" --version 2>&1 | grep -q 'version=0.68.0'; then ok "lazygit runs"; else bad "lazygit: $("$HOME/.local/bin/lazygit" --version 2>&1)"; fi
if git --version 2>&1 | grep -q '^git version'; then ok "git runs"; else bad "git: $(git --version 2>&1)"; fi
rc=0
(cd "$repo" && sh install.sh list) >"$out" 2>&1 || rc=$?
has_re "^gh +macos +n/a " "gh is macOS only: the container host provides it"

echo "## Download path: sh -c \"\$(curl ...)\" with no clone"
mkdir -p "$work/archive/dotfiles-main" "$work/empty"
cp -R "$src/." "$work/archive/dotfiles-main/"
rm -rf "$work/archive/dotfiles-main/.git"
tar -czf "$work/archive.tar.gz" -C "$work/archive" dotfiles-main
for attempt in first second; do
  rc=0
  (cd "$work/empty" && DOTFILES_ARCHIVE_URL="file://$work/archive.tar.gz" DOTFILES_HOME="$work/dl" \
    sh -c "$(cat "$src/install.sh")" - list) >"$out" 2>&1 || rc=$?
  status 0 "$rc" "$attempt download runs the downloaded installer"
done
has_re "^homebrew +macos +n/a" "the downloaded catalog is used"
if [ -f "$work/dl/.dotfiles-download" ]; then ok "download is marked"; else bad "no marker"; fi
rc=0
(cd "$work/empty" && DOTFILES_ARCHIVE_URL="file://$work/archive.tar.gz" DOTFILES_HOME="$work/dl" \
  sh <"$src/install.sh") >"$out" 2>&1 || rc=$?
status 0 "$rc" "piped into sh (curl ... | sh) installs the default selection"
has "installing the default selection" "the piped run is the unattended install"
mkdir -p "$work/mine"
: >"$work/mine/keep"
rc=0
(cd "$work/empty" && DOTFILES_ARCHIVE_URL="file://$work/archive.tar.gz" DOTFILES_HOME="$work/mine" \
  sh -c "$(cat "$src/install.sh")" - list) >"$out" 2>&1 || rc=$?
status 1 "$rc" "refuses to replace a folder it did not create"
if [ -f "$work/mine/keep" ]; then ok "that folder is untouched"; else bad "folder was replaced"; fi

echo
echo "# $pass passed, $fail failed"
rm -rf "$work"
[ "$fail" -eq 0 ]
