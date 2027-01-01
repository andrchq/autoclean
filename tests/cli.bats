#!/usr/bin/env bats

setup() {
  bats_require_minimum_version 1.5.0
  repo=$(cd -- "$BATS_TEST_DIRNAME/.." && pwd -P)
  app=$repo/autoclean
  conf=$BATS_TEST_TMPDIR/test.conf
  umask 077
}

# Only parse the arguments, even if a future regression accepts a dangerous
# combination. This helper has no execution or filesystem action functions.
parse() {
  # shellcheck source=lib/runtime.sh
  source "$repo/lib/runtime.sh"
  # shellcheck source=lib/cli.sh
  source "$repo/lib/cli.sh"
  parse_cli "$@"
}

@test "English help, Russian help, version and legacy entry point" {
  run "$app" --help
  [ "$status" -eq 0 ]
  [[ $output == *'Usage: autoclean'* ]]
  run "$app" --help --lang ru
  [ "$status" -eq 0 ]
  [[ $output == *'Использование: autoclean'* ]]
  run bash "$repo/cleanup-server.sh" --version
  [ "$output" = "autoclean $(<"$repo/VERSION")" ]
  "$app" --version --json | python3 -c 'import json,sys; assert json.load(sys.stdin)["version"]'
}

@test "non-TTY defaults to preview and respects NO_COLOR" {
  run env NO_COLOR=1 "$app" </dev/null
  [ "$status" -eq 0 ]
  [[ $output == *'Read only. No cleanup.'* && $output != *$'\033'* ]]
  run "$app" --interactive </dev/null
  [ "$status" -eq 2 ]
}

@test "JSON is a single document and repeated actions do not inflate totals" {
  "$app" --safe --cache --tmp --dry-run --json --no-color >"$conf"
  python3 - "$conf" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["mode"] == "dry-run" and d["schema"] == 1
assert [x["action"] for x in d["actions"]] == ["cache", "tmp"]
assert d["unlinked_bytes"] == 0
assert d["estimated_bytes"] == sum(x["estimated_bytes"] for x in d["actions"])
assert d["available_delta_bytes"] == d["after"]["available_bytes"] - d["before"]["available_bytes"]
assert "free_inodes" in d["before"] and "total_inodes" in d["after"]
PY
}

@test "dry-run, analyze and legacy options can never turn into apply" {
  local args
  for args in '--apply --cache --dry-run' '--dry-run --apply --cache' '--analyze --apply --cache' \
    '--apply --audit --safe' '--yes --dry-run' '--dry-run --yes' '--apply' \
    '--scheduled-task 20260903120000-101 --dry-run' '--docker-volumes' '--autoremove' \
    '--truncate-logs' '--apply --docker' '--interactive --json' '--config' '--yes'; do
    # shellcheck disable=SC2086
    run parse $args
    [ "$status" -eq 2 ]
  done
}

@test "each destructive service or retention action needs its own acknowledgement" {
  local opt
  for opt in --journal --docker-builder --rotated-logs --crash-dumps; do
    run parse --apply "$opt"
    [ "$status" -eq 2 ]
    [[ $output == *'--confirm-'* ]]
  done
  run parse --apply --journal --docker-builder --confirm-journal
  [ "$status" -eq 2 ]
  run parse --dry-run --journal --confirm-journal
  [ "$status" -eq 2 ]
  run parse --apply --cache --confirm-logs
  [ "$status" -eq 2 ]
}

@test "malformed limits, paths and unexpected input fail before a scan" {
  local opt
  for opt in '--tmp-age-days 00' '--cache-age-days -1' '--tmp-age-days 3651' \
    '--journal-max-age 5m' '--min-large-size 1' '--active-log-min-size 0M' \
    '--large-file-limit 101' '--lang es' '--exclude ../../var' '--exclude /tmp/../etc' \
    '--lang ru --lang en' '--lang --dry-run' '--bogus'; do
    # shellcheck disable=SC2086
    run parse $opt
    [ "$status" -eq 2 ]
  done
  run "$app" --tmp-age-days "n[\$(exit 42)]"
  [ "$status" -eq 2 ]
  run "$app" --exclude $'/tmp/\nbad'
  [ "$status" -eq 2 ]
}

@test "config is parsed as data and rejects duplicates, symlinks, special files and unsafe modes" {
  local marker=$BATS_TEST_TMPDIR/unexpected
  printf 'lang=ru\nlang=en\n' >"$conf"
  run "$app" --config "$conf" --version
  [ "$status" -eq 2 ]
  printf "tmp_age_days=\$(touch %s)\n" "$marker" >"$conf"
  run "$app" --config "$conf" --version
  [ "$status" -eq 2 ]
  [ ! -e "$marker" ]
  printf 'apply=true\n' >"$conf"
  run "$app" --config "$conf" --version
  [ "$status" -eq 2 ]
  printf 'lang=e\000n\n' >"$conf"
  run "$app" --config "$conf" --version
  [ "$status" -eq 2 ]
  printf 'lang=en\n' >"$conf"
  ln -s "$conf" "$conf.link"
  run "$app" --config "$conf.link" --version
  [ "$status" -eq 2 ]
  mkfifo "$conf.pipe"
  run timeout 10 "$app" --config "$conf.pipe" --version
  [ "$status" -eq 2 ]
  chmod 666 "$conf"
  run "$app" --config "$conf" --version
  [ "$status" -eq 2 ]
}

@test "CLI overrides config independent of order and exclusions accumulate" {
  printf 'lang=ru\ncache_age_days=60\nexclude=/var/cache\nexclude=/var/log' >"$conf"
  run "$app" --lang en --config "$conf" --help
  [ "$status" -eq 0 ]
  [[ $output == *'Usage: autoclean'* && $output == *'--cache-age-days N (60)'* ]]
  "$app" --exclude /var/tmp/ --config "$conf" --safe --json >"$conf.result"
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert all(a["status"]=="excluded" for a in d["actions"])' "$conf.result"
}

@test "installation lock is honored and JSON errors are parseable" {
  exec 8<"$repo"
  flock -n 8
  run --separate-stderr "$app" --version --json
  [ "$status" -eq 4 ]
  run --separate-stderr "$app" --json
  exec 8<&-
  [ "$status" -eq 4 ]
  python3 -c 'import sys,json; d=json.load(sys.stdin); assert d["error"]=="busy" and d["exit_code"]==4' <<<"$output"
}

@test "missing command produces dependency code before a worker runs" {
  run bash -c 'source "$1/lib/runtime.sh"; language=en; json=false; PATH=/nonexistent; require_tools flock' _ "$repo"
  [ "$status" -eq 3 ]
  [[ $output == *flock* ]]
}

@test "non-root can preview but cannot apply changes" {
  if ((EUID == 0)); then skip "run the user suite as a normal user"; fi
  run "$app" --dry-run --no-color
  [ "$status" -eq 0 ]
  [[ $output == *metadata* ]]
  run "$app" --apply --safe
  [ "$status" -eq 3 ]
  run env PATH=/nonexistent "$app" --dry-run
  [ "$status" -eq 3 ]
}

@test "analysis reports observations separately from actions" {
  run --separate-stderr "$app" --analyze --min-large-size 1M --large-file-limit 2 --json
  [[ $status == 0 || $status == 1 ]]
  python3 -c '
import sys, json
r=json.load(sys.stdin)
a=r["analysis"]
assert r["mode"]=="analyze" and not r["unlinked_bytes"]
assert len(a["large_files"])<=2 and len(a["directories"])<=2
assert {"packages", "journal_usage", "docker_usage", "podman_usage"}==set(a["probes"])
assert r["exit_code"]==int(sys.argv[1])' "$status" <<<"$output"
}
