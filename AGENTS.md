# Instructions for coding agents

This repo is public. Anyone can read it, fork it and run it, and it is used in courses.

## Hard rules

- **Nothing private or employer-specific.** No work email addresses, company hostnames, cloud
  profiles, tokens or internal URLs. Public tools (for example `gh` or `kubectl`) are fine as
  opt-in items.
- **POSIX `sh` only**, in `install.sh`, `lib/`, `items/` and `tests/`. Start scripts with `#!/bin/sh`
  and `set -eu`. Never use `[[ ]]`, `==` inside `[ ]`, arrays, `set -o pipefail`, `{a,b}`,
  `function`, `source`, `local` or `$'...'`.
  - macOS `/bin/sh` is bash 3.2 and accepts all of those. Ubuntu's `sh` (dash) rejects them, or
    in the case of `{a,b}` silently does the wrong thing. **A pass on macOS proves nothing.**
- **Run `sh tests/docker.sh` after every change.** It runs `shellcheck -s sh` and the test suite
  on Ubuntu 24.04, native and amd64.
- **`set -e` is switched off inside a function called from `if`, `&&`, `||` or `!`.** The
  functions in `lib/` check each step themselves with `|| return`.
- **`item.conf` is read with `awk`, never sourced.** It holds data only.
- **The unattended install never prompts.** Every widget in `lib/ui.sh` has a default for runs with
  nobody at the terminal, or returns 3 (skip). Never read from the terminal directly; use the widgets.
- **No uninstall feature.** Unticking an item only removes it from the selection.
- **No binaries in the repo.** fzf (pinned, checksum-verified) is downloaded into `~/.cache/dotfiles/`.
- **Commits use the owner's personal git identity, set in this clone's local config.** Check
  `git config --local user.email` before committing; never fall back to a global identity.

## Layout

| Path | What it is |
|---|---|
| `install.sh` | Entry point. Finds or downloads the repo, then dispatches commands. |
| `lib/common.sh` | Logging, OS and arch detection, root/sudo, `apt_install`, `brew_install`, downloads. Item scripts source it. |
| `lib/catalog.sh` | Reads `item.conf`, resolves dependencies, runs installs, `list`. |
| `lib/ui.sh` | The widgets: messages, `ui_box`, `ui_table`, `ui_choose`, `ui_pick`, `ui_confirm`, `ui_input`, `ui_secret`. |
| `lib/ui-helper.sh` | Runs inside fzf while `ui_pick` or `ui_pick_os` is open: live dependency ticking, preview. |
| `lib/menu.sh` | The menus, built from the widgets: `menu`, `pick`, `configure`. |
| `items/<name>/` | One folder per installable item. |
| `selection-macos.txt`, `selection-ubuntu.txt` | What the unattended install sets up on each system. One name per line. |
| `tests/` | `run.sh` (the suite, inside a container), `docker.sh` (runs it everywhere), test items. |

## Item format

`items/<name>/item.conf` holds `key=value` lines. Names use `a-z`, `0-9` and `-`.

| Key | Meaning |
|---|---|
| `description` | One line for the menu. No `\|` or tabs: the menu drops `\|`. |
| `category` | One word, for example `editor`, `terminal`, `font`. The menus show a tree: a row per category with its items under it, and ticking the category ticks them all. `list` is grouped by it too. |
| `os` | Space-separated: `macos`, `ubuntu` (Ubuntu and its derivatives; Debian runs as `ubuntu`, untested). Empty means every OS. |
| `needs` | Space-separated machine needs: `gui` (a desktop; without one the item is n/a), `root` (it asks for the admin password, for example a cask that runs a `.pkg` installer; a run with nobody at the terminal skips it). |
| `requires` | Items to install first. List direct requirements only; the installer follows the chain. |
| `always` | `yes`: installed on every run on its OS, never shown in menus. |
| `brew`, `cask` | Homebrew formulae and casks (macOS). Tap formulae (`user/tap/name`) work. |
| `apt` | Ubuntu packages. Installed only when missing, or always when updating. |
| `check` | Shell command that exits 0 when the item is installed. Without it, the item's packages are checked. |

Optional scripts: `install-macos.sh`, `install-ubuntu.sh`. They run after the packages, get
`DOTFILES_ROOT`, `DOTFILES_OS`, `DOTFILES_ARCH`, `DOTFILES_ITEM`, `DOTFILES_ITEM_DIR` and
`DOTFILES_UPDATE` (`1` when the item is already installed and is being updated), and can source
`"$DOTFILES_ROOT/lib/common.sh"`. To skip instead of fail, print a `warn` saying why, then exit 3.

Graphical items (`needs=gui`) are tested by installing, not by looking at them: CI sets
`DOTFILES_GUI=1`, which makes a headless Linux runner count as a desktop. The tests then check that
`check=` passes, that the app runs `--version` with no display, and that any config is in place.
macOS runners install the real cask.

An item with a script must set `check=`: without it, nothing can tell that the item is installed, so
every unattended run would run its script again. Checks run with `~/.local/bin` and Homebrew on PATH.

Other `.sh` files in an item folder are helpers its scripts source, for example
`items/lazyvim/starter.sh`, shared by both systems.

Downloads and the user's files:

- **Pin every download:** a version in the script and the release's SHA-256, fetched with
  `fetch_checked URL SHA256 FILE`. Take the digests from the GitHub release.
- **No root for user tools:** unpack releases to `~/.local/opt/<name>-<version>` and link the command
  with `link_bin FILE [NAME]`, which puts it in `~/.local/bin` and adds one guarded PATH line to `~/.profile` and
  `~/.bashrc` (Linux) or `~/.zprofile` (macOS), once.
- **Never lose a config the user already has,** not even when updating: it may be their own work.
  Install a default config only where none exists. If a tool's own setup replaces a config, it must
  keep the old one (for example `nvim-config-setup` moves it to `~/.config/nvim.<timestamp>`), and a
  git checkout is left alone: warn and exit 3 before installing anything.
- An item needs `requires=homebrew` only when it has no `brew`/`cask` line but its script uses
  Homebrew; with one, the dependency is added automatically. Not for an item that also runs on
  Linux (`requires=homebrew` would block it there): Homebrew is installed first on every Mac anyway,
  as `items/kitty` relies on.

Tool items (one package each):

- **Linux means a simple devcontainer** (Fer, 2026-12-22): no Kubernetes, cloud vendors, terraform
  or duckdb there, and no git hosting CLIs (`gh`, `glab`, Git Credential Manager): "for git, we
  should rely on what the host vendor give us". Ask before giving such an item a Linux install.
- **apt only for the same program:** Ubuntu's `yq` is a different tool from Homebrew's, so
  `items/yq` downloads mikefarah's release on Ubuntu; Ubuntu's ImageMagick is version 6, so that
  item is `os=macos`. When apt only renames the command
  (`fdfind`, `batcat`), an `install-ubuntu.sh` links it under the usual name with
  `link_bin FILE NAME`.
- **Not tested on Ubuntu? Then `os=macos`.** An item claiming an OS must have a way to install
  there; `sh tests/catalog.sh` fails otherwise, and CI runs it on both systems.
- **Casks that run a `.pkg`** ask for the admin password: set `needs=root`. The catalog check reads
  the cask's artifacts and fails when it is missing.
- **Taps need trust (Homebrew 7):** Homebrew will not load a package from a third-party tap
  until someone runs `brew trust`. A formula named in full (`user/tap/name`) is let through by
  `brew install`, so tap formulae work on a fresh Mac. A tap cask is not: `brew_install` skips it
  with a warning that gives the `brew trust --cask` command. The installer never trusts anything
  itself, and `tests/catalog.sh` reads tap packages from the tap's files instead of asking Homebrew.
- **When Homebrew renames or moves a package** (the Azure CLI went from formula to cask), the old
  one may still be on the Mac and hold the same paths. Install through a script that leaves the
  old one alone with a warning, as `items/azure-cli` does.
- CI installs only a few real items; the rest are checked by name.

Item scripts can ask the user through the widgets, for example
`email=$(ui_input "Your git email")`. With nobody at the terminal a widget returns its
default; without one it returns 3, and `set -e` turns that into "skipped".

Config collisions: when two items write the same file, install order decides. Items install
dependencies first, so the more specific item runs last and wins. Revisit if collisions multiply.

## Widgets (`lib/ui.sh`)

- Messages: `ui_msg none|ok|info|warn|error TEXT`, `ui_title`, `ui_box LINE...`, `ui_table` (TSV on stdin).
- Widgets: `ui_choose`, `ui_pick`, `ui_pick_os`, `ui_confirm`, `ui_input`, `ui_secret`. Each prints its answer on stdout
  and draws on the terminal. Esc returns 3.
- The look is gum's: purple headers (256-colour 99), pink cursor and ticks (212). It is set once, in `ui_fzf`.
- fzf flags are version-sensitive. `UI_FZF_VERSION` is pinned; when you bump it, update the three
  checksums and run the real-fzf tests in `tests/run.sh` (they type keys through `script`).
- `ui_pick` finds lines by position for live ticking, so its search box stays off. Its `--groups`
  option draws category rows: ticking one ticks its members (the rules are at the top of
  `lib/ui-helper.sh`); group values never come out of the widget.
- `ui_pick_os` (configure) ticks per system on one screen. fzf holds one tick per row, so the
  ticks live in files in `UI_PICK_DIR`; `m` and `l` run the helper's `toggle`, then `reload-sync` redraws
  the rows. They never change order, so the cursor keeps its place. Not `--track`: while it searches
  for the item after a reload, fzf drops keys typed meanwhile (Enter included). The rules are `ui_pick`'s, run
  per system (`use_os` in `lib/ui-helper.sh`). Its stand-in answer is `macos: a b ubuntu: c`.
- `ui_icons` picks the marks: `DOTFILES_ICONS`, else Nerd Font glyphs when kitty's builtin Nerd
  Font is there (kitty 0.36+), else emoji in a UTF-8 locale, else letters. Installing a font would not
  help: the terminal that draws the menu must use it, and it may run on another machine.
- Gum 2.0.2 was dropped: its checkbox menu reports nothing until Enter, so it cannot tick dependencies live.

## chezmoi: a standing rule

chezmoi is deliberately not used. Tell the owner **when it is time to introduce it**, meaning when
work starts on something that needs it, not when the topic merely comes up:

- a config file needs more variants than one OS check can handle;
- private values must be written into config files, for example from a password manager
  (chezmoi templates can read several directly);
- per-machine prompts, or answers that must be kept per machine.
