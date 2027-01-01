#!/bin/bash
# Shared by the local installer, uninstaller and release builder.

die() {
  printf 'autoclean: %s\n' "$*" >&2
  exit 1
}

require_tools() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null || die "Missing dependency: $tool"
  done
}

# Keep both lists explicit. Additional checkout files, including private notes,
# must never become part of a root installation or release.
payload=(
  VERSION LICENSE autoclean uninstall.sh scripts/install-common.sh
  lib/cli.sh lib/runtime.sh lib/actions.sh lib/report.sh lib/ui.sh
  lib/schedule.sh lib/fs.py lib/report.py
  completions/autoclean.bash man/autoclean.1
  examples/autoclean.conf examples/autoclean.service
  examples/autoclean.timer examples/autoclean.cron
)
release_files=(
  "${payload[@]}" install.sh cleanup-server.sh
  README.md README.ru.md CHANGELOG.md SECURITY.md RELEASE_NOTES.md
  CONTRIBUTING.md SUPPORT.md ROADMAP.md CODE_OF_CONDUCT.md
  docs/AUDIT.md docs/positioning.md docs/operations.md docs/verification.md docs/demo.gif
)

read_version() {
  local number='(0|[1-9][0-9]*)' pre build='[0-9A-Za-z-]+'
  pre="($number|[0-9]*[A-Za-z-][0-9A-Za-z-]*)"
  [[ -f VERSION && ! -L VERSION ]] || die 'Missing or unsafe VERSION'
  version=$(<VERSION)
  [[ $version =~ ^$number\.$number\.$number(-$pre(\.$pre)*)?(\+$build(\.$build)*)?$ ]] \
    || die 'Invalid VERSION'
}

file_mode() {
  case $1 in
    autoclean | cleanup-server.sh | install.sh | uninstall.sh) printf '755' ;;
    *) printf '644' ;;
  esac
}

check_files() {
  local file
  for file in "$@"; do
    [[ -f $file && ! -L $file && $(realpath -e -- "$file") == "$PWD/$file" ]] \
      || die "Missing or unsafe file: $file"
  done
}

copy_files() {
  local dest=$1 file
  shift
  for file in "$@"; do
    install -D -m "$(file_mode "$file")" -- "$file" "$dest/$file"
  done
}

validate_path() {
  local path=$1
  [[ $path == /* && $path != *[[:cntrl:]]* && $(realpath -ms -- "$path") == "$path" ]] \
    || die 'Use a normalized absolute path without control characters'
  case $path in
    / | /bin | /sbin | /lib | /lib64 | /home | /root | /var | /tmp | /var/tmp | \
      /proc | /proc/* | /sys | /sys/* | /dev | /dev/* | /etc | /etc/* | /boot | /boot/*)
      die "Unsafe destination: $path"
      ;;
  esac
}

# Walk from the filesystem root without chmod, chown, or following links.
# A sticky temporary directory may be an ancestor of a private test prefix.
ensure_dir() {
  local action=$1 dir=$2 owner mode
  [[ ! -L $dir ]] || die "Refusing symlink: $dir"
  if [[ ! -e $dir ]]; then
    if [[ $action == uninstall ]]; then
      # Stop at the first missing ancestor. A later lookup could follow
      # a newly created symlink under a sticky directory.
      if [[ $base == "$dir" || $base == "$dir/"* ]]; then
        printf 'autoclean is not installed under %s\n' "$base"
        exit 0
      fi
      return 0
    fi
    mkdir -m 755 -- "$dir"
  fi
  [[ -d $dir ]] || die "Not a directory: $dir"
  read -r owner mode < <(stat -c '%u %a' -- "$dir")
  ((owner == EUID || owner == 0)) || die "Untrusted directory owner: $dir"
  if ((8#$mode & 0022)); then
    [[ $dir == /tmp || $dir == /var/tmp ]] || die "Untrusted directory permissions: $dir"
    ((owner == 0 && (8#$mode & 01000))) || die "Unsafe temporary directory: $dir"
  fi
}

links=(bin/autoclean bin/autoclean-uninstall share/man/man1/autoclean.1 share/bash-completion/completions/autoclean)
targets=(../lib/autoclean/autoclean ../lib/autoclean/uninstall.sh ../../../lib/autoclean/man/autoclean.1 ../../../lib/autoclean/completions/autoclean.bash)
dirs=(scripts lib completions man examples)

parse_destination() {
  local action=$1 prefix='' destdir=''
  requested=''
  shift
  while (($#)); do
    case $1 in
      --help | -h)
        printf 'Usage: %s.sh [--user | --prefix PATH] [--destdir PATH] [--version VERSION]\n' "$action"
        exit 0
        ;;
      --user)
        [[ ! $prefix && ${HOME:-} ]] || die 'Choose one prefix and set HOME'
        prefix=$HOME/.local
        ;;
      --prefix)
        [[ ! $prefix && ${2:-} ]] || die 'Choose one absolute --prefix'
        prefix=$2
        shift
        ;;
      --destdir)
        [[ ! $destdir && ${2:-} ]] || die 'Expected one absolute --destdir'
        destdir=$2
        shift
        ;;
      --version)
        [[ ! $requested && ${2:-} ]] || die 'Expected one --version'
        requested=$2
        shift
        ;;
      *) die "Unknown option: $1" ;;
    esac
    shift
  done
  if [[ ! $prefix ]]; then
    if [[ $action == uninstall && $PWD == */lib/autoclean ]]; then
      prefix=${PWD%/lib/autoclean}
    elif ((EUID == 0)); then
      prefix=/usr/local
    else
      prefix=${HOME:?Set HOME or specify --prefix}/.local
    fi
  fi
  destdir=${destdir:-${DESTDIR:-}}
  validate_path "$prefix"
  [[ ! $destdir ]] || validate_path "$destdir"
  base=$destdir$prefix
  tree=$base/lib/autoclean
}

verify_source() {
  read_version
  [[ ! $requested || $requested == "$version" ]] || die "This source contains version $version"
  if [[ -e SHA256SUMS || -L SHA256SUMS ]]; then
    check_files SHA256SUMS "${release_files[@]}"
    # Retain exactly the verified checksums for the staged copy. The first
    # entries in the release manifest are always the installation payload.
    payload_hashes=$(sha256sum -- "${payload[@]}")
    {
      printf '%s\n' "$payload_hashes"
      sha256sum -- "${release_files[@]:${#payload[@]}}"
    } | cmp -s -- SHA256SUMS - || die 'Release checksum mismatch'
  else
    check_files "${payload[@]}"
    payload_hashes=$(sha256sum -- "${payload[@]}")
  fi
}

prepare_destination() {
  local action=$1 dir part path='' i actual
  local -a parts
  parse_destination "$@"
  require_tools cmp find flock readlink rm rmdir sha256sum stat wc
  if [[ $action == install ]]; then
    require_tools install ln mkdir mktemp mv
    verify_source
  fi
  IFS=/ read -ra parts <<<"$base"
  for part in "${parts[@]:1}"; do
    path+=/$part
    ensure_dir "$action" "$path"
  done
  ensure_dir "$action" "$base/lib"
  if [[ -d $base/lib ]]; then
    exec 9<"$base/lib"
    flock -n 9 || die 'Installation directory is busy'
  fi
  for dir in bin share share/man share/man/man1 share/bash-completion share/bash-completion/completions; do
    ensure_dir "$action" "$base/$dir"
  done
  [[ ! -L $tree ]] || die "Refusing symlink: $tree"
  for i in "${!links[@]}"; do
    path=$base/${links[i]}
    if [[ -d $tree ]]; then
      [[ -L $path && $(stat -c '%u' -- "$path") == "$EUID" ]] \
        && IFS= read -r -d '' actual < <(readlink -z -- "$path") \
        && [[ $actual == "${targets[i]}" ]] || die "Changed or missing link: $path"
    else
      [[ ! -e $path && ! -L $path ]] || die "Already exists: $path"
    fi
  done
  if [[ -e $tree ]]; then
    [[ -d $tree ]] || die "Unexpected installation path: $tree"
    exec 8<"$tree"
    flock -n 8 || die 'autoclean is in use'
    verify_install
    if [[ $action == uninstall && $requested && $requested != "$(<"$tree/VERSION")" ]]; then
      die 'Installed version does not match --version'
    fi
  elif [[ $action == uninstall ]]; then
    printf 'autoclean is not installed under %s\n' "$base"
    exit 0
  fi
  for dir in lib bin share/man/man1 share/bash-completion/completions; do
    [[ -w $base/$dir ]] || die "Not writable: $base/$dir"
  done
}

verify_install() (
  local dir file count mount
  cd -- "$tree" || die "Invalid installation: $tree"
  [[ -r /proc/self/mountinfo ]] || die 'Need Linux procfs to check mounts'
  while read -r _ _ _ _ mount _; do
    printf -v mount '%b' "$mount"
    [[ $mount != "$tree" && $mount != "$tree/"* ]] || die "Mounted installation path: $mount"
  done </proc/self/mountinfo
  for dir in . "${dirs[@]}"; do
    [[ -d $dir && ! -L $dir && $(stat -c '%u %a' -- "$dir") == "$EUID 755" ]] \
      || die "Untrusted directory: $tree/$dir"
  done
  for file in "${payload[@]}" .autoclean.sha256; do
    [[ -f $file && ! -L $file && $(stat -c '%u %h %a' -- "$file") == "$EUID 1 $(file_mode "$file")" ]] \
      || die "Changed installation file: $tree/$file"
  done
  count=$(find . -xdev -mindepth 1 -printf . | wc -c)
  ((count == ${#payload[@]} + ${#dirs[@]} + 1)) || die "Unexpected files under $tree"
  sha256sum -- "${payload[@]}" | cmp -s -- .autoclean.sha256 - || die "Modified installation: $tree"
)

# Only called on our private staging directory or a verified installation.
# Never use manifest entries as paths, and never recursively delete a prefix.
remove_payload() {
  local dir=$1 file
  local -a files=()
  for file in "${payload[@]}" .autoclean.sha256; do files+=("$dir/$file"); done
  rm -f -- "${files[@]}"
  for file in "${dirs[@]}"; do
    if [[ -d $dir/$file ]]; then rmdir -- "$dir/$file"; fi
  done
  rmdir -- "$dir"
}
