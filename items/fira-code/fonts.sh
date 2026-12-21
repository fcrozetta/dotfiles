# shellcheck shell=sh
# font_present PATTERN: true when a font file matching PATTERN is in the user's or the system's font
# folders, on macOS or Linux. Used by item.conf's check and by the install scripts.
font_present() {
  for _fp_dir in "$HOME/Library/Fonts" /Library/Fonts "${XDG_DATA_HOME:-$HOME/.local/share}/fonts" \
    "$HOME/.fonts" /usr/share/fonts /usr/local/share/fonts; do
    if [ ! -d "$_fp_dir" ]; then continue; fi
    if [ -n "$(find "$_fp_dir" -maxdepth 3 -name "$1" -print 2>/dev/null | head -n 1)" ]; then return 0; fi
  done
  return 1
}
