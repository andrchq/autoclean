#!/usr/bin/env bats

setup() {
  bats_require_minimum_version 1.5.0
  base=$(cd -- "$BATS_TEST_DIRNAME/.." && pwd -P)
  # shellcheck source=lib/runtime.sh
  source "$base/lib/runtime.sh"
  # shellcheck source=lib/cli.sh
  source "$base/lib/cli.sh"
  work=$BATS_TEST_TMPDIR
  # shellcheck source=lib/actions.sh
  source "$base/lib/actions.sh"
  # Never invoke a real service in these tests.
  # shellcheck disable=SC2329
  worker() {
    printf '%s\n' "$@" >>"$work/called"
    [[ ${fail_worker:-false} == false ]]
  }
  # shellcheck disable=SC2329
  local_socket() { return 0; }
}

@test "Docker maintenance uses only the local builder with an age filter" {
  export DOCKER_HOST=tcp://invalid.example DOCKER_CONTEXT=remote
  external_command docker
  grep -Fxq 'unix:///run/docker.sock' "$work/called"
  grep -Fxq -- '-i' "$work/called"
  [ "$(tail -5 "$work/called" | paste -sd ' ')" = 'builder prune --filter until=168h --force' ]
  run ! grep -Eq 'volume|--all|remote|invalid|^system$|^container$|^image$' "$work/called"
}

@test "opaque Docker cleanup is skipped whenever a file exclusion is present" {
  actions=(docker)
  excludes=(/var/lib/docker)
  prepare_external
  grep -Fq excluded "$work/external"
  apply_external
  [ ! -e "$work/called" ]
}

@test "a preflight error blocks external mutations" {
  printf 'docker\tplanned\t168h\n' >"$work/external"
  status=1
  apply_external
  grep -Fq blocked "$work/external"
  [ ! -e "$work/called" ]
}

@test "a failed Docker command records the failed step" {
  printf 'docker\tplanned\t168h\n' >"$work/external"
  fail_worker=true
  apply_external
  [ "$status" -eq 1 ]
  grep -Fq $'docker\tfailed' "$work/external"
}

@test "signals stop the worker, release the lock and preserve public JSON" {
  local pid rc=0 i dir
  # This is a separate shell. Its worker only sleeps in its own session.
  bash -c '
    base=$1; source "$base/lib/runtime.sh"
    language=en json=true
    exec {session_fd}<"$base"
    flock -n "$session_fd" || exit 4
    begin_session
    printf "%s\n" "$work" >"$2/created"
    worker sleep 90 >"$work/worker"
  ' _ "$base" "$work" >"$work/public" 2>"$work/err" &
  pid=$!
  for ((i = 0; i < 200; i++)); do
    if [[ -s $work/created ]]; then
      read -r dir <"$work/created"
      [[ -e $dir/worker ]] && break
    fi
    sleep 0.05
  done
  kill -TERM "$pid"
  wait "$pid" || rc=$?
  [ "$rc" -eq 143 ]
  [ ! -d "$dir" ]
  grep -q interrupted "$work/public"
  flock -n "$base" true
}
