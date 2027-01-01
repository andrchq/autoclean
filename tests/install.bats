#!/usr/bin/env bats

setup() {
  : "${BATS_TEST_TMPDIR:?A disposable Bats test directory is required}"
  [[ $BATS_TEST_TMPDIR == /* && $BATS_TEST_TMPDIR != / && -d $BATS_TEST_TMPDIR ]] || return 1
  umask 077
  repo=$(cd -- "$BATS_TEST_DIRNAME/.." && pwd -P)
  version=$(<"$repo/VERSION")
  prefix="$BATS_TEST_TMPDIR/test prefix [x] & friends"
  export HOME="$BATS_TEST_TMPDIR/home"
  unset DESTDIR
  mkdir -- "$HOME"
}

@test "local install, repeat, installed CLI and uninstall preserve unrelated files" {
  mkdir -p -- "$prefix/bin"
  echo legacy >"$prefix/bin/cll"
  bash "$repo/install.sh" --prefix "$prefix" --version "$version"
  [ "$(readlink "$prefix/bin/autoclean")" = ../lib/autoclean/autoclean ]
  [ -f "$prefix/share/man/man1/autoclean.1" ]
  [ -f "$prefix/share/bash-completion/completions/autoclean" ]
  [ -f "$prefix/lib/autoclean/examples/autoclean.timer" ]
  cmp -- "$repo/LICENSE" "$prefix/lib/autoclean/LICENSE"
  run "$prefix/bin/autoclean" --version
  [ "$status" -eq 0 ]
  [[ $output == *"$version"* ]]
  bash "$repo/install.sh" --prefix "$prefix"
  run bash "$repo/uninstall.sh" --prefix "$prefix" --version 0.0.0-wrong
  [ "$status" -ne 0 ]
  if ((EUID == 0)); then
    "$prefix/bin/autoclean-uninstall" --prefix "$prefix" --version "$version"
  else
    "$prefix/bin/autoclean-uninstall" --version "$version"
  fi
  [ ! -e "$prefix/lib/autoclean" ]
  [ ! -L "$prefix/bin/autoclean" ]
  [ ! -L "$prefix/bin/autoclean-uninstall" ]
  [ ! -L "$prefix/share/man/man1/autoclean.1" ]
  [ ! -L "$prefix/share/bash-completion/completions/autoclean" ]
  [ "$(<"$prefix/bin/cll")" = legacy ]
  bash "$repo/uninstall.sh" --prefix "$prefix"
}

@test "user install uses HOME without activating services" {
  bash "$repo/install.sh" --user
  [ -x "$HOME/.local/bin/autoclean" ]
  [ ! -e "$HOME/.config/systemd" ]
  bash "$repo/uninstall.sh" --user
  [ ! -e "$HOME/.local/lib/autoclean" ]
}

@test "DESTDIR and --destdir create relocatable relative links" {
  stage="$BATS_TEST_TMPDIR/staging"
  DESTDIR="$stage" bash "$repo/install.sh" --prefix "$prefix"
  [ ! -e "$prefix" ]
  [ -x "$stage$prefix/bin/autoclean" ]
  bash "$repo/uninstall.sh" --destdir "$stage" --prefix "$prefix"
  [ ! -e "$stage$prefix/lib/autoclean" ]
}

@test "invalid paths, arguments and versions are rejected before writes" {
  for bad in / /etc /proc/sys relative "$prefix/../elsewhere" "$prefix//bad" "$prefix/" $'/bad\nname'; do
    run bash "$repo/install.sh" --destdir "$BATS_TEST_TMPDIR/staging" --prefix "$bad"
    [ "$status" -ne 0 ]
  done
  run bash "$repo/install.sh" --prefix "$prefix" --version 0.0.0-incorrect
  [ "$status" -ne 0 ]
  run bash "$repo/install.sh" --prefix "$prefix" --user
  [ "$status" -ne 0 ]
  run bash "$repo/install.sh" --prefix "$prefix" --destdir
  [ "$status" -ne 0 ]
  run bash "$repo/install.sh" --prefix "$prefix" --destdir "$HOME" --destdir "$HOME"
  [ "$status" -ne 0 ]
  [ ! -e "$prefix" ]
  [ ! -e "$BATS_TEST_TMPDIR/staging" ]
}

@test "symlinked prefix and intermediate paths are refused" {
  mkdir -- "$prefix"
  ln -s -- "$prefix" "$BATS_TEST_TMPDIR/redirect"
  run bash "$repo/install.sh" --prefix "$BATS_TEST_TMPDIR/redirect/sub"
  [ "$status" -ne 0 ]
  [ ! -e "$prefix/sub" ]
  ln -s -- "$HOME" "$prefix/lib"
  run bash "$repo/install.sh" --prefix "$prefix"
  [ "$status" -ne 0 ]
  run bash "$repo/uninstall.sh" --prefix "$prefix"
  [ "$status" -ne 0 ]
  [ ! -e "$HOME/autoclean" ]
}

@test "untrusted directory permissions prevent installation" {
  mkdir -m 0777 -- "$prefix"
  run bash "$repo/install.sh" --prefix "$prefix"
  [ "$status" -ne 0 ]
  [ ! -e "$prefix/lib" ]
}

@test "an existing command and a foreign directory are never overwritten" {
  mkdir -p -- "$prefix/bin"
  echo foreign >"$prefix/bin/autoclean"
  run bash "$repo/install.sh" --prefix "$prefix"
  [ "$status" -ne 0 ]
  [ "$(<"$prefix/bin/autoclean")" = foreign ]
  mkdir -p -- "$prefix/other/lib/autoclean"
  echo kept >"$prefix/other/lib/autoclean/data"
  run bash "$repo/install.sh" --prefix "$prefix/other"
  [ "$status" -ne 0 ]
  [ "$(<"$prefix/other/lib/autoclean/data")" = kept ]
}

@test "updates and uninstall refuse unknown files or local edits before unlinking" {
  bash "$repo/install.sh" --prefix "$prefix"
  tree="$prefix/lib/autoclean"
  echo private >"$tree/extra"
  run bash "$repo/uninstall.sh" --prefix "$prefix"
  [ "$status" -ne 0 ]
  [ -x "$prefix/bin/autoclean" ]
  mv -- "$tree/extra" "$HOME/saved"
  echo local >>"$tree/lib/cli.sh"
  for script in install uninstall; do
    run bash "$repo/$script.sh" --prefix "$prefix"
    [ "$status" -ne 0 ]
    [ -x "$prefix/bin/autoclean" ]
    [ "$(tail -n 1 -- "$tree/lib/cli.sh")" = local ]
  done
}

@test "installed uninstaller verifies its helper before sourcing it" {
  bash "$repo/install.sh" --prefix "$prefix"
  echo '# local edit' >>"$prefix/lib/autoclean/scripts/install-common.sh"
  run "$prefix/bin/autoclean-uninstall" --prefix "$prefix"
  [ "$status" -ne 0 ]
  [[ $output == *'Uninstaller checksum mismatch'* ]]
  [ -x "$prefix/bin/autoclean" ]
}

@test "changed links and hardlinks prevent removal" {
  bash "$repo/install.sh" --prefix "$prefix"
  ln -- "$prefix/lib/autoclean/autoclean" "$HOME/extra-link"
  run bash "$repo/uninstall.sh" --prefix "$prefix"
  [ "$status" -ne 0 ]
  [ -x "$HOME/extra-link" ]
  unlink "$HOME/extra-link"
  ln -sfT -- "$HOME" "$prefix/bin/autoclean"
  run bash "$repo/uninstall.sh" --prefix "$prefix"
  [ "$status" -ne 0 ]
  [ "$(readlink "$prefix/bin/autoclean")" = "$HOME" ]
  [ -d "$HOME" ]
}

@test "a concurrent installation cannot replace a live tree" {
  bash "$repo/install.sh" --prefix "$prefix"
  exec 8<"$prefix/lib"
  flock -n 8
  run bash "$repo/uninstall.sh" --prefix "$prefix"
  [ "$status" -ne 0 ]
  [[ $output == *busy* ]]
  [ -x "$prefix/bin/autoclean" ]
  exec 8<&-
}

@test "upgrade and uninstall respect the CLI directory lock" {
  bash "$repo/install.sh" --prefix "$prefix"
  exec 7<"$prefix/lib/autoclean"
  flock -n 7
  for action in install uninstall; do
    run bash "$repo/$action.sh" --prefix "$prefix"
    [ "$status" -ne 0 ]
    [[ $output == *'in use'* ]]
  done
  exec 7<&-
  [ -x "$prefix/bin/autoclean" ]
}

@test "reproducible release installs from its checksum-verified contents" {
  src=$BATS_TEST_TMPDIR/src
  cd -- "$repo"
  # shellcheck source=scripts/install-common.sh
  source scripts/install-common.sh
  read_version
  copy_files "$src" "${release_files[@]}" scripts/dist.sh
  cd -- "$src"
  echo local >OSS_APPLICATION.md
  echo local >lib/private.sh
  echo local >docs/private.md
  mv LICENSE LICENSE.orig
  run bash scripts/dist.sh
  [ "$status" -ne 0 ]
  [[ $output == *'Missing or unsafe file: LICENSE'* ]]
  [ ! -e dist/SHA256SUMS ]
  mv LICENSE.orig LICENSE
  bash scripts/dist.sh
  first=$(<dist/SHA256SUMS)
  bash scripts/dist.sh
  [ "$(<dist/SHA256SUMS)" = "$first" ]
  cd -- dist
  sha256sum --check --strict SHA256SUMS
  name=autoclean-$version
  tar -xzf "$name.tar.gz"
  cd -- "$name"
  sha256sum --check --strict SHA256SUMS
  cmp -- "$repo/LICENSE" LICENSE
  grep -Fxq -- "$(sha256sum -- LICENSE)" SHA256SUMS
  [ ! -e OSS_APPLICATION.md ]
  [ ! -e lib/private.sh ]
  [ ! -e docs/private.md ]
  ./install.sh --prefix "$prefix" --version "$version"
  cmp -- LICENSE "$prefix/lib/autoclean/LICENSE"
  "$prefix/bin/autoclean" --version
  ./uninstall.sh --prefix "$prefix"
  echo edit >>LICENSE
  run ./install.sh --prefix "$prefix"
  [ "$status" -ne 0 ]
  [[ $output == *checksum* ]]
  [ ! -L "$prefix/bin/autoclean" ]
  cp -- "$repo/LICENSE" LICENSE
  echo edit >>lib/cli.sh
  run ./install.sh --prefix "$prefix"
  [ "$status" -ne 0 ]
  [[ $output == *checksum* ]]
  [ ! -L "$prefix/bin/autoclean" ]
}
