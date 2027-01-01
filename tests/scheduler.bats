#!/usr/bin/env bats

setup() {
  bats_require_minimum_version 1.5.0
  repo=$(cd -- "$BATS_TEST_DIRNAME/.." && pwd -P)
  # shellcheck source=lib/schedule.sh
  source "$repo/lib/schedule.sh"
  unit_dir=$BATS_TEST_TMPDIR/units
  mkdir -m 755 "$unit_dir"
  job_id=20260903120000-101
  period=daily
  job_time=0405
  days=-
  profile=preview
  # The scheduler calls this test double through the sourced module.
  # shellcheck disable=SC2329
  unit_ctl() {
    printf '%s\n' "$*" >>"$BATS_TEST_TMPDIR/calls"
    if [[ $1 == daemon-reload && ${override_on_reload:-false} == true ]]; then
      dropins=/run/systemd/system/autoclean-job-.service.d/override.conf
    fi
    if [[ $1 == show ]]; then
      case $2 in
        --property=FragmentPath) printf '%s/%s\n' "${fragment_dir:-$unit_dir}" "$4" ;;
        --property=DropInPaths) printf '%s\n' "${dropins:-}" ;;
      esac
    fi
    [[ ${fail_command:-none} != "$1" ]]
  }
}

@test "legacy time formats normalize and invalid clock values fail" {
  local raw
  for raw in '00:00' '0000' '00 00' '00,00' '00.00'; do
    [ "$(normalize_time_value "$raw")" = 00:00 ]
  done
  [ "$(normalize_time_value 2359)" = 23:59 ]
  for raw in 24:00 12:60 1:00 120 abcd ''; do run ! normalize_time_value "$raw"; done
}

@test "day validation rejects invalid lists and unit injection" {
  [ "$(normalize_month_days '31, 1,01,15,15')" = 1,15,31 ]
  local value
  for value in '' 0 32 '1;2' 'a,2' '1,' $'1\n2'; do run ! normalize_month_days "$value"; done
  validate_week_days 'Mon,Wed,Sun'
  for value in '' Mon,Mon 'Mon,' $'Mon\nExecStart=unsafe'; do run ! validate_week_days "$value"; done
  run ! delete_job ../unsafe
  [ ! -e "$BATS_TEST_TMPDIR/calls" ]
}

@test "weekly and monthly schedules only produce supported commands" {
  period=weekly days=Mon,Thu job_time=2215 profile=cache
  validate_job
  run render_unit timer
  [[ $output == *'OnCalendar=Mon *-*-* 22:15:00'* && $output == *'OnCalendar=Thu *-*-* 22:15:00'* ]]
  run render_unit service
  [[ $output == *'ExecStart=/usr/local/bin/autoclean --apply --cache --no-color'* ]]
  period=monthly days='31, 1,15' job_time=01.20
  validate_job
  run render_unit timer
  [[ $output == *'OnCalendar=*-*-01 01:20:00'* && $output == *'OnCalendar=*-*-31 01:20:00'* ]]
  profile=docker
  run ! validate_job
}

@test "create, verify, edit and delete only a generated pair in the fixture" {
  ((EUID == 0)) || skip "root-owned unit checks"
  write_job new
  load_job "$job_id"
  grep -Fxq 'Persistent=true' "$unit_dir/$unit.timer"
  grep -Fxq 'OnCalendar=*-*-* 04:05:00' "$unit_dir/$unit.timer"
  profile=analyze job_time=06,45
  write_job edit
  load_job "$job_id"
  [ "$job_time" = 06:45 ]
  grep -Fq -- '--analyze' "$unit_dir/$unit.service"
  delete_job "$job_id"
  [ ! -e "$unit_dir/$unit.timer" ]
  [ ! -e "$unit_dir/$unit.service" ]
  grep -Fxq "disable --now $unit.timer" "$BATS_TEST_TMPDIR/calls"
  [ "$(grep -Fxc "stop $unit.timer $unit.service" "$BATS_TEST_TMPDIR/calls")" = 2 ]
}

@test "editing refuses symlinked and modified units" {
  ((EUID == 0)) || skip "root-owned unit checks"
  write_job new
  load_job "$job_id"
  echo '# local edit' >>"$unit_dir/$unit.timer"
  run ! write_job edit
  run ! delete_job "$job_id"
  [ -f "$unit_dir/$unit.timer" ]
  mv "$unit_dir/$unit.timer" "$unit_dir/kept"
  ln -s "$unit_dir/kept" "$unit_dir/$unit.timer"
  run ! load_job "$job_id"
}

@test "effective systemd overrides prevent activation, editing and deletion" {
  ((EUID == 0)) || skip "root-owned unit checks"
  dropins=/run/systemd/system/autoclean-job-.service.d/override.conf
  run ! write_job new
  [ ! -e "$unit_dir/autoclean-job-$job_id.timer" ]
  run ! grep -Eq '^enable ' "$BATS_TEST_TMPDIR/calls"
  unset dropins
  write_job new
  fragment_dir=/usr/lib/systemd/system
  run ! write_job edit
  run ! delete_job "$job_id"
  unset fragment_dir
  load_job "$job_id"
}

@test "activation failure rolls back both units" {
  ((EUID == 0)) || skip "root-owned unit checks"
  write_job new
  load_job "$job_id"
  fail_command=enable
  profile=tmp
  run write_job edit
  [ "$status" -ne 0 ]
  load_job "$job_id"
  [ "$profile" = preview ]
}

@test "an override discovered during reload never restarts the previous timer" {
  ((EUID == 0)) || skip "root-owned unit checks"
  # shellcheck source=lib/runtime.sh
  source "$repo/lib/runtime.sh"
  language=en
  write_job new
  load_job "$job_id"
  : >"$BATS_TEST_TMPDIR/calls"
  profile=cache override_on_reload=true
  run write_job edit
  [ "$status" -ne 0 ]
  [[ $output == *'Systemd overrides detected'* ]]
  run ! grep -Eq '^(start|enable) ' "$BATS_TEST_TMPDIR/calls"
  grep -Fq -- '--dry-run --safe' "$unit_dir/$unit.service"
  [ "$(find "$unit_dir" -mindepth 1 | wc -l)" -eq 2 ]
}

@test "editing an inactive timer never enables or starts it" {
  ((EUID == 0)) || skip "root-owned unit checks"
  write_job new
  load_job "$job_id"
  : >"$BATS_TEST_TMPDIR/calls"
  fail_command=is-active
  run ! write_job edit
  run ! grep -Eq '^(start|enable|stop|disable) ' "$BATS_TEST_TMPDIR/calls"
  load_job "$job_id"
}

@test "an apply timer cannot silently lose a custom retention policy or exclusion" {
  # shellcheck disable=SC2329
  tr_text() { printf '%s' "$1"; }
  # shellcheck disable=SC2329
  log() { printf '%s\n' "$2"; }
  # shellcheck disable=SC2329
  choose() {
    if [[ $1 == Schedule ]]; then choice=0; else choice=2; fi
  }
  excludes=(/var/cache)
  config='' cache_days=30 tmp_days=14
  run edit_job new <<<"04:00"
  [ "$status" -ne 0 ]
  [[ $output == *'Custom policies'* ]]
  excludes=()
  cache_days=90
  run edit_job new <<<"04:00"
  [ "$status" -ne 0 ]
  [[ $output == *'Custom policies'* ]]
  [ ! -e "$BATS_TEST_TMPDIR/calls" ]
}
