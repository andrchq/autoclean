#!/bin/bash -p
set -euo pipefail
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
unset CDPATH BASH_ENV ENV GLOBIGNORE
self=$(realpath -e -- "${BASH_SOURCE[0]}")
cd -P -- "${self%/*}"
helper=scripts/install-common.sh
[[ -f $helper && ! -L scripts && ! -L $helper ]] || {
  echo 'Missing or unsafe uninstaller helper' >&2
  exit 1
}
manifest=SHA256SUMS
if [[ $PWD == */lib/autoclean || ! -e install.sh ]]; then manifest=.autoclean.sha256; fi
if [[ $manifest == .autoclean.sha256 || -e $manifest || -L $manifest ]]; then
  if [[ ! -f $manifest || -L $manifest ]] || ! grep -Fxq -- "$(sha256sum -- "$helper")" "$manifest"; then
    echo 'Uninstaller checksum mismatch' >&2
    exit 1
  fi
fi
# shellcheck source=scripts/install-common.sh
source scripts/install-common.sh
prepare_destination uninstall "$@"

# Detach the verified payload first. Restore it and any missing links if
# detaching a link fails. Never recursively remove a prefix or foreign files.
require_tools mktemp mv ln
stage=$(mktemp -d -- "$base/lib/.autoclean.XXXXXXXXXX")
rollback() {
  local i
  trap - EXIT INT TERM HUP
  if [[ -d $stage/old ]]; then
    mv -T -- "$stage/old" "$tree"
    for i in "${!links[@]}"; do
      if [[ ! -L $base/${links[i]} ]]; then
        ln -sT -- "${targets[i]}" "$base/${links[i]}"
      fi
    done
  fi
  rmdir -- "$stage"
}
trap rollback EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
mv -T -- "$tree" "$stage/old"
for link in "${links[@]}"; do rm -- "$base/$link"; done
trap - EXIT
remove_payload "$stage/old"
rmdir -- "$stage"
printf 'Uninstalled autoclean from %s\n' "$base"
