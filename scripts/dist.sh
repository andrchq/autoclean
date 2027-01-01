#!/bin/bash -p
set -euo pipefail
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
unset CDPATH BASH_ENV ENV GLOBIGNORE GZIP TAR_OPTIONS POSIXLY_CORRECT
umask 022
self=$(realpath -e -- "${BASH_SOURCE[0]}")
cd -P -- "${self%/*}/.."
[[ ! -L scripts && ! -L scripts/install-common.sh ]] || {
  echo 'Unsafe build helper' >&2
  exit 1
}
# shellcheck source=scripts/install-common.sh
source scripts/install-common.sh
(($# == 0)) || die 'Usage: bash scripts/dist.sh'
require_tools flock gzip install mkdir mktemp mv rm sha256sum tar
read_version
check_files "${release_files[@]}"
epoch=${SOURCE_DATE_EPOCH:-0}
[[ $epoch =~ ^[0-9]{1,12}$ ]] || die 'Invalid SOURCE_DATE_EPOCH'
name=autoclean-$version
[[ ! -L dist ]] || die 'Refusing a symlinked dist directory'
mkdir -p -- dist
exec 9<dist
flock -n 9 || die 'Another release build is in progress'
for target in "dist/$name.tar.gz" dist/SHA256SUMS; do
  [[ ! -L $target && (! -e $target || -f $target) ]] || die "Unsafe build target: $target"
done

stage=$(mktemp -d -- "$PWD/dist/.build.XXXXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
mkdir -- "$stage/$name"
copy_files "$stage/$name" "${release_files[@]}"
(
  cd -- "$stage/$name"
  sha256sum -- "${release_files[@]}" >SHA256SUMS
)
(
  cd -- "$stage"
  tar --sort=name --format=gnu --owner=0 --group=0 --numeric-owner --mtime="@$epoch" \
    -cf - -- "$name" | gzip -n -9 >"$name.tar.gz"
  sha256sum -- "$name.tar.gz" >SHA256SUMS
)
mv -fT -- "$stage/$name.tar.gz" "dist/$name.tar.gz"
mv -fT -- "$stage/SHA256SUMS" dist/SHA256SUMS
printf 'Built dist/%s.tar.gz and dist/SHA256SUMS\n' "$name"
