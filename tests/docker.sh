#!/bin/sh
# Runs every check in containers. Needs docker and network access.
#   1. shellcheck in POSIX sh mode
#   2. tests/run.sh on Debian 12 and Ubuntu 24.04, native and amd64
#   3. the message for an unsupported system, on Alpine
#   4. git ignores none of the installer's files (an ignored lib/ would never be committed)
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

for image in debian:bookworm-slim ubuntu:24.04; do
  for platform in native linux/amd64; do
    step "$image ($platform)"
    if [ "$platform" = native ]; then
      set -- docker run --rm -v "$repo:/src:ro" "$image" sh /src/tests/run.sh
    else
      set -- docker run --rm --platform "$platform" -v "$repo:/src:ro" "$image" sh /src/tests/run.sh
    fi
    if ! "$@"; then failed="$failed $image($platform)"; fi
  done
done

step "alpine:3 (unsupported)"
rc=0
msg=$(docker run --rm -v "$repo:/src:ro" alpine:3 sh /src/install.sh 2>&1) || rc=$?
echo "$msg"
case "$rc:$msg" in
  1:*"unsupported system (alpine)"*) echo "ok: refused with a clear message" ;;
  *) failed="$failed alpine" ;;
esac

step "git ignores none of the installer's files"
if [ -e .git ]; then
  ignored=$(git ls-files --others --ignored --exclude-standard -- install.sh lib items tests selection.txt .github)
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
