#!/bin/sh
# Runs every check in containers. Needs docker and network access.
#   1. shellcheck in POSIX sh mode
#   2. tests/run.sh on Ubuntu 24.04, native and amd64
#   3. git ignores none of the installer's files (an ignored lib/ would never be committed)
set -eu
repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo"
failed=""

step() { printf '\n######## %s\n' "$*"; }

step "shellcheck"
if docker run --rm -v "$repo:/src:ro" -w /src koalaman/shellcheck:stable -s sh \
  install.sh lib/*.sh items/*/*.sh tests/*.sh tests/items/*/*.sh; then
  echo "clean"
else
  failed="$failed shellcheck"
fi

image=ubuntu:24.04
for platform in native linux/amd64; do
  step "$image ($platform)"
  if [ "$platform" = native ]; then
    set -- docker run --rm -v "$repo:/src:ro" "$image" sh /src/tests/run.sh
  else
    set -- docker run --rm --platform "$platform" -v "$repo:/src:ro" "$image" sh /src/tests/run.sh
  fi
  if ! "$@"; then failed="$failed $image($platform)"; fi
done

step "git ignores none of the installer's files"
if [ -e .git ]; then
  ignored=$(git ls-files --others --ignored --exclude-standard -- install.sh lib items tests selection-macos.txt selection-ubuntu.txt .github)
  if [ -z "$ignored" ]; then echo "clean"; else echo "$ignored"; failed="$failed gitignore"; fi
else
  echo "not a git clone, skipped"
fi

echo
if [ -n "$failed" ]; then
  echo "FAILED:$failed"
  exit 1
fi
echo "all checks passed"
