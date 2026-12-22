# dotfiles

One repo that sets up a machine the way I work: macOS laptops, and Ubuntu (tested on 24.04) for
servers, GitHub Codespaces, DevPod and dev containers. Debian works too, with a warning that it is
not tested. Pick what you want from a
menu, or let it install a saved selection without asking anything.

It is public on purpose. If you follow one of my courses, this gives you the same tools
and the same look as in the videos.

## Start

**A brand-new machine, no git yet:**

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/fcrozetta/dotfiles/main/install.sh)" - menu
```

This downloads the repo to `~/.local/share/dotfiles` and opens the menu. Leave out
`- menu` to install the default selection with no questions.

**From a clone:**

```sh
git clone https://github.com/fcrozetta/dotfiles ~/dotfiles
cd ~/dotfiles
./install.sh menu
```

## Codespaces, DevPod and dev containers

They all clone the repo and run `install.sh`, which installs the system's default selection
(`selection-ubuntu.txt` in a container) without prompting.

- **GitHub Codespaces:** Settings → Codespaces → Dotfiles, then pick this repo or your fork.
- **DevPod:** `devpod up <workspace> --dotfiles https://github.com/fcrozetta/dotfiles`, or set it once
  with `devpod context set-options -o DOTFILES_URL=https://github.com/fcrozetta/dotfiles`.
- **VS Code dev containers:** in your user settings:

  ```json
  "dotfiles.repository": "fcrozetta/dotfiles",
  "dotfiles.installCommand": "install.sh"
  ```

**A course or project repo**, so everyone who opens it gets the same setup: one line in
`.devcontainer/devcontainer.json`:

```json
"postCreateCommand": "curl -fsSL https://raw.githubusercontent.com/fcrozetta/dotfiles/main/install.sh | sh"
```

Use this only where everyone should get these dotfiles, such as a course. In a team
project, use the personal settings above instead.

## Commands

```text
./install.sh                  install the default selection, no questions
./install.sh install ITEM...  install these items and what they require; installed ones are updated
./install.sh menu             menu: install items now, or configure the default selection
./install.sh --menu           the same (also -m)
./install.sh list             every item and its state on this machine
./install.sh --dry-run ...    show what would happen, change nothing
```

- Items that do not fit the machine are skipped with the reason: another OS, or a
  desktop app on a headless server.
- On macOS, Homebrew is always installed first.
- In the menu, ticking an item ticks what it needs and unticking it unticks them again. The line under
  the list shows each item's dependencies.
- Nothing is ever uninstalled. A config you already have is kept: `lazyvim` never touches an existing
  `~/.config/nvim`, and `neovim-config` moves a plain folder aside as `~/.config/nvim.<timestamp>` and
  leaves a git checkout alone.
- Tools downloaded on Linux go to `~/.local`; the installer adds `~/.local/bin` to PATH in your
  shell profile, so open a new terminal after the first install.

## Items

| Item | What it sets up |
|---|---|
| `homebrew` | Homebrew (macOS, always) |
| `neovim` | Neovim. On Linux, the official release in `~/.local`: apt's is too old. |
| `lazyvim` | LazyVim's starter config, git, tree-sitter and a C compiler |
| `neovim-config` | My Neovim config, on top of LazyVim (macOS) |
| `kitty` | The kitty terminal (needs a desktop). On Linux, the official release in `~/.local`, with an app menu entry. |
| `kitty-config` | My kitty config: theme, kittens, tab colors (macOS). Keeps what `kitty.conf` already has. |
| `fira-code` | Fira Code and FiraCode Nerd Font (needs a desktop). |

Then one item per command-line tool and app I use, in the categories `cli`, `terminal`, `editor`,
`git`, `containers`, `kubernetes`, `cloud`, `cloudflare`, `tailscale`, `dev`, `data`, `media` and
`apps`. `./install.sh list`
shows them all. Most are macOS only, from Homebrew; the ones Ubuntu's apt has as the same program
install on Ubuntu too, and `yq`, `helix`, `uv` and `lazygit` come from their own releases there
(apt's `yq` is another program; apt has no Helix, uv or lazygit). They install the program only:
setting it up (start Colima, configure dnsmasq, add direnv's shell hook) is up to you.

Linux is for a simple devcontainer, so Kubernetes, cloud vendors, terraform and duckdb stay macOS
only. So do `gh` and `glab`: the container host provides them (Codespaces has `gh` installed and
signed in). `git` is a Linux-only item, ticked in `selection-ubuntu.txt`; macOS has Apple's.

The menu groups items by category, as a tree: tick a category to tick everything in it, then untick
what you don't want.

`configure` sets the defaults for both systems on one screen. Each row has a mark for macOS and one
for Linux: `m` ticks the row for macOS, `l` for Linux, and a blank mark means that system cannot have
the item. The marks are Nerd Font glyphs in kitty (it has the font built in), emoji where the
terminal speaks UTF-8, and the letters `M` and `L` elsewhere. `DOTFILES_ICONS=nerd`, `emoji` or
`letters` picks one, for example `nerd` in another terminal set to a Nerd Font.

## Make it yours

Fork the repo, then:

1. Run `./install.sh configure` in your clone. It saves your choices to `selection-macos.txt` and
   `selection-ubuntu.txt` (Linux: dev containers and Codespaces).
2. Commit and push. Your machines and codespaces now install your selection.

To add a tool, create `items/<name>/item.conf`. For a tool that is one package:

```ini
description=Fast grep
brew=ripgrep
apt=ripgrep
```

The full format is in [AGENTS.md](AGENTS.md#item-format).

## Tests

`sh tests/docker.sh` runs shellcheck and the test suite on Ubuntu 24.04 (native and amd64),
in Docker. `sh tests/catalog.sh` checks the catalog without installing anything: every item has
a way to install on each OS it claims, and every Homebrew (on a Mac) or apt (on Ubuntu) name exists.

## License

Apache-2.0. Created by Fernando Crozetta.
