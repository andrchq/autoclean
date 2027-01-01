#!/bin/bash -p
set -euo pipefail
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
unset CDPATH BASH_ENV ENV GLOBIGNORE
umask 022
self=$(realpath -e -- "${BASH_SOURCE[0]}")
cd -P -- "${self%/*}"
helper=scripts/install-common.sh
[[ -f $helper && ! -L scripts && ! -L $helper ]] || {
  echo 'Missing or unsafe installer helper' >&2
  exit 1
}
if [[ -e SHA256SUMS || -L SHA256SUMS ]]; then
  if [[ ! -f SHA256SUMS || -L SHA256SUMS ]] || ! grep -Fxq -- "$(sha256sum -- "$helper")" SHA256SUMS; then
    echo 'Release checksum mismatch' >&2
    exit 1
  fi
fi
# shellcheck source=scripts/install-common.sh
source scripts/install-common.sh
prepare_destination install "$@"

# Build beside the final tree, so publication only needs a local rename.
stage=$(mktemp -d -- "$base/lib/.autoclean.XXXXXXXXXX")
created=()
finish_install() {
  local i
  trap - EXIT INT TERM HUP
  if [[ -d $stage/old ]]; then
    if [[ ! -d $stage/new ]]; then
      remove_payload "$stage/old"
    else
      mv -T -- "$stage/old" "$tree"
    fi
  fi
  if [[ -d $stage/new ]]; then
    for i in "${created[@]}"; do rm -f -- "$base/${links[i]}"; done
    remove_payload "$stage/new"
  fi
  rmdir -- "$stage"
}
trap finish_install EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

mkdir -m 755 -- "$stage/new"
printf '%s\n' "$payload_hashes" >"$stage/new/.autoclean.sha256"
copy_files "$stage/new" "${payload[@]}"
(cd -- "$stage/new" && sha256sum --strict --check --quiet .autoclean.sha256)
if [[ -d $tree ]]; then
  mv -T -- "$tree" "$stage/old"
else
  for i in "${!links[@]}"; do
    ln -sT -- "${targets[i]}" "$base/${links[i]}"
    created+=("$i")
  done
fi
mv -T -- "$stage/new" "$tree"
printf 'Installed autoclean %s in %s/bin\n' "$version" "$base"
