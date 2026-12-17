# Sourced by install-macos.sh and install-debian.sh: put LazyVim's starter config in place.
# An existing config is never moved or replaced, not even in an update: it may be the user's own work.
nvim_conf="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
if [ -e "$nvim_conf" ] || [ -L "$nvim_conf" ]; then
  info "kept the existing $nvim_conf (LazyVim's starter goes only where there is no config)"
else
  info "cloning LazyVim's starter into $nvim_conf"
  mkdir -p "${nvim_conf%/*}"
  git clone -q --depth 1 https://github.com/LazyVim/starter "$nvim_conf"
  rm -rf "$nvim_conf/.git"
  info "plugins download the first time you run nvim"
fi
