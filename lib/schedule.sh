#!/bin/bash
# New jobs use exact, reproducible pairs of units. Never import v1 config.
unit_dir=/etc/systemd/system
normalize_time_value() {
  local input="$1" hour minute
  local separated_regex='^([0-9]{2})[: ,.]{1}([0-9]{2})$'

  if [[ "$input" =~ ^[0-9]{4}$ ]]; then
    hour="${input:0:2}"
    minute="${input:2:2}"
  elif [[ "$input" =~ $separated_regex ]]; then
    hour="${BASH_REMATCH[1]}"
    minute="${BASH_REMATCH[2]}"
  else
    return 1
  fi

  ((10#$hour <= 23 && 10#$minute <= 59)) || return 1
  printf '%s:%s\n' "$hour" "$minute"
}

normalize_month_days() {
  local input="$1" value day result=''
  [[ $input != *, && $input != *[!0-9,\ ]* ]] || return 1
  local -a values
  local -A seen=()
  IFS=',' read -r -a values <<<"$input"
  ((${#values[@]} > 0)) || return 1

  for value in "${values[@]}"; do
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    [[ "$value" =~ ^[0-9]{1,2}$ ]] || return 1
    day=$((10#$value))
    ((day >= 1 && day <= 31)) || return 1
    seen["$day"]=1
  done

  for day in {1..31}; do
    [[ "${seen[$day]:-}" == 1 ]] || continue
    [[ -z "$result" ]] || result+=','
    result+="$day"
  done
  [[ -n "$result" ]] || return 1
  printf '%s\n' "$result"
}

validate_week_days() {
  local input="$1" day
  local -a days
  local -A seen=()
  [[ -n "$input" && $input != *, && $input != *$'\n'* ]] || return 1
  IFS=',' read -r -a days <<<"$input"
  for day in "${days[@]}"; do
    case "$day" in Mon | Tue | Wed | Thu | Fri | Sat | Sun) ;; *) return 1 ;; esac
    [[ -z "${seen[$day]:-}" ]] || return 1
    seen["$day"]=1
  done
}

validate_job() {
  [[ $job_id =~ ^[0-9]{14}-[0-9]{1,16}$ ]] || return 1
  job_time=$(normalize_time_value "$job_time") || return 1
  case $period in
    daily) [[ $days == - ]] || return 1 ;;
    weekly) validate_week_days "$days" || return 1 ;;
    monthly) days=$(normalize_month_days "$days") || return 1 ;;
    *) return 1 ;;
  esac
  case $profile in
    analyze) job_args='--analyze' ;;
    preview) job_args='--dry-run --safe' ;;
    safe | cache | tmp) job_args="--apply --$profile" ;;
    *) return 1 ;;
  esac
  unit="autoclean-job-$job_id"
}

render_unit() {
  local day
  local -a list
  printf '# autoclean-v2 %s %s %s %s\n' "$period" "$days" "$job_time" "$profile"
  printf '[Unit]\nDescription=autoclean %s (%s)\n\n' "$job_id" "$profile"
  if [[ $1 == service ]]; then
    cat <<EOF
StartLimitIntervalSec=5min
StartLimitBurst=3

[Service]
Type=exec
RestartForceExitStatus=4
RestartSec=60s
ExecStart=/usr/local/bin/autoclean $job_args --no-color
UMask=0077
Nice=10
IOSchedulingClass=idle
NoNewPrivileges=yes
ProtectHome=yes
ProtectSystem=full
PrivateDevices=yes
RestrictAddressFamilies=AF_UNIX
EOF
    return
  fi
  printf '[Timer]\n'
  IFS=, read -ra list <<<"$days"
  for day in "${list[@]}"; do
    case $period in
      daily) printf 'OnCalendar=*-*-* %s:00\n' "$job_time" ;;
      weekly) printf 'OnCalendar=%s *-*-* %s:00\n' "$day" "$job_time" ;;
      monthly) printf 'OnCalendar=*-*-%02d %s:00\n' "$day" "$job_time" ;;
    esac
  done
  printf 'Persistent=true\nAccuracySec=1min\n\n[Install]\nWantedBy=timers.target\n'
}

load_job() {
  local mark signature type file
  job_id=$1
  [[ $job_id =~ ^[0-9]{14}-[0-9]{1,16}$ ]] || return 1
  unit="autoclean-job-$job_id"
  for type in timer service; do
    file="$unit_dir/$unit.$type"
    [[ -f $file && ! -L $file && ! -e $file.d && ! -L $file.d ]] || return 1
    [[ $(stat -c '%u:%a:%h' -- "$file") == '0:644:1' ]] || return 1
  done
  read -r mark signature period days job_time profile <"$unit_dir/$unit.timer" || return 1
  [[ $mark == '#' && $signature == autoclean-v2 ]] && validate_job || return 1
  cmp -s -- "$unit_dir/$unit.timer" <(render_unit timer) \
    && cmp -s -- "$unit_dir/$unit.service" <(render_unit service) \
    && verify_loaded_units
}

unit_ctl() {
  env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C systemctl --no-pager "$@"
}

verify_loaded_units() {
  local type actual
  # Include runtime, vendor and prefix drop-ins in the check. A local
  # filename alone cannot identify the command systemd will execute.
  for type in service timer; do
    actual=$(unit_ctl show --property=FragmentPath --value "$unit.$type") || return 1
    [[ $actual == "$unit_dir/$unit.$type" ]] || return 1
    actual=$(unit_ctl show --property=DropInPaths --value "$unit.$type") || return 1
    [[ -z $actual ]] || return 1
  done
}

# Stage next to the destination. On activation failure restore the previous pair.
write_job() (
  local type stage saved_args=("$period" "$days" "$job_time" "$profile") old=false committed=false
  local enabled=false active=false
  validate_job || return 1
  if [[ $1 == edit || $1 == delete ]]; then
    load_job "$job_id" || return 1
    old=true
    if unit_ctl is-enabled --quiet "$unit.timer"; then enabled=true; fi
    if unit_ctl is-active --quiet "$unit.timer"; then active=true; fi
    if [[ $1 == edit ]]; then
      # Don't re-enable jobs that an administrator has paused.
      $enabled && $active || return 1
      period=${saved_args[0]} days=${saved_args[1]} job_time=${saved_args[2]} profile=${saved_args[3]}
      validate_job || return 1
    fi
  elif [[ $1 == new ]]; then
    for type in service timer service.d timer.d; do
      [[ ! -e $unit_dir/$unit.$type && ! -L $unit_dir/$unit.$type ]] || return 1
    done
  else return 1; fi
  stage=$(mktemp -d -- "$unit_dir/.autoclean.XXXXXXXXXX") || return 1
  restore_job() {
    trap - EXIT INT TERM HUP
    if ! $committed && [[ -f $stage/updating ]]; then
      unit_ctl disable --now "$unit.timer" >/dev/null 2>&1 || :
      for type in service timer; do
        if $old; then
          mv -fT -- "$stage/old.$type" "$unit_dir/$unit.$type" || return 1
        else
          rm -f -- "$unit_dir/$unit.$type" || return 1
        fi
      done
      unit_ctl daemon-reload || return 1
      # A reload can reveal a new administrator override even after the
      # original files have been restored. Do not start a different command.
      if $old && ! verify_loaded_units; then
        log warning "$(tr_text 'Systemd overrides detected. Check the stopped job before enabling it.' \
          'Обнаружены изменения systemd. Проверьте остановленное задание перед включением.')"
      else
        if $enabled; then unit_ctl enable "$unit.timer" || return 1; fi
        if $active; then unit_ctl start "$unit.timer" || return 1; fi
      fi
    fi
    rm -f -- "$stage"/{updating,service,timer,old.service,old.timer}
    rmdir -- "$stage"
  }
  trap restore_job EXIT
  trap 'exit 1' INT TERM HUP
  for type in service timer; do
    if [[ $1 != delete ]]; then
      render_unit "$type" >"$stage/$type" && chmod 644 "$stage/$type" || return 1
    fi
    if $old; then cp -p -- "$unit_dir/$unit.$type" "$stage/old.$type" || return 1; fi
  done
  : >"$stage/updating" || return 1
  # A previous busy run may be queued for RestartSec. Stopping only the timer
  # would let it run a newly edited profile before the new scheduled time.
  if $old; then unit_ctl stop "$unit.timer" "$unit.service" || return 1; fi
  if [[ $1 == delete ]]; then
    unit_ctl disable --now "$unit.timer" || return 1
    rm -- "$unit_dir/$unit.timer" "$unit_dir/$unit.service" || return 1
    unit_ctl daemon-reload || return 1
  else
    for type in service timer; do
      mv -fT -- "$stage/$type" "$unit_dir/$unit.$type" || return 1
    done
    unit_ctl daemon-reload && verify_loaded_units && unit_ctl enable --now "$unit.timer" || return 1
  fi
  committed=true
)

delete_job() {
  load_job "$1" && write_job delete
}

edit_job() {
  local operation=$1 input
  local -a periods=(daily weekly monthly) profiles=(analyze preview safe cache tmp)
  if [[ $operation == new ]]; then
    job_id="$(date +%Y%m%d%H%M%S)-$$$RANDOM" job_time=03:00 days=-
  fi
  choose "$(tr_text 'Schedule' 'Расписание')" "$(tr_text Daily Ежедневно)" \
    "$(tr_text Weekly 'По дням недели')" "$(tr_text Monthly 'По числам месяца')" || return 0
  period=${periods[choice]}
  if [[ $period == daily ]]; then
    days=-
  else
    if [[ $period == weekly ]]; then
      printf '  Mon,Wed,Fri [%s] > ' "$days"
    else printf '  1,15,31 [%s] > ' "$days"; fi
    IFS= read -r input || return 0
    days=${input:-$days}
  fi
  printf '  HH:MM [%s] > ' "$job_time"
  IFS= read -r input || return 0
  job_time=${input:-$job_time}
  choose "$(tr_text 'Job defaults' 'Профиль задачи')" '--analyze' '--dry-run --safe' \
    '--apply --safe' '--apply --cache' '--apply --tmp' || return 0
  profile=${profiles[choice]}
  validate_job || return 1
  # Never silently discard exclusions or retention settings for a future run.
  if [[ $job_args == --apply* ]] && [[ -n $config || ${#excludes[@]} != 0 || $cache_days != 30 || $tmp_days != 14 ]]; then
    log error "$(tr_text 'Custom policies need an explicit systemd unit or cron entry.' \
      'Для своих настроек задайте отдельный юнит systemd или запись cron.')"
    return 1
  fi
  render_unit timer
  printf '\n  %s · %s\n' "$(date +%Z)" "$job_args"
  confirm_word "$(tr_text 'Schedule with built-in defaults only. Persistent timers catch up after downtime.' \
    'Только встроенные настройки. Пропущенный запуск выполнится после включения.')" SAVE || return 0
  write_job "$operation"
}

schedule_menu() {
  local file id dir
  local -a ids=() labels=()
  if ((EUID != 0)) || [[ ! -d /run/systemd/system || ! -d $unit_dir || $self != /usr/local/lib/autoclean/autoclean ||
    ! /usr/local/bin/autoclean -ef $self ]] || ! type -P systemctl >/dev/null; then
    log info "$(tr_text 'Jobs need root, systemd and the /usr/local install.' 'Нужны root, systemd и установка в /usr/local.')"
    pause_menu
    return 0
  fi
  require_tools systemctl date cmp cp chmod
  for dir in /etc /etc/systemd "$unit_dir"; do
    [[ ! -L $dir && $(stat -c '%u:%a' "$dir") == 0:755 ]] || fatal 3 unsafe_runtime
  done
  lock_changes
  for file in "$unit_dir"/autoclean-job-*.timer; do
    [[ -f $file ]] || continue
    id=${file##*/autoclean-job-}
    id=${id%.timer}
    if load_job "$id"; then
      ids+=("$id")
      labels+=("$job_time  $period $days  $job_args")
    else
      log warning "$(tr_text 'Ignoring modified unit' 'Пропуск изменённой задачи')"
    fi
  done
  choose systemd "${labels[@]}" "$(tr_text 'New job' 'Новая задача')" "$(tr_text Back Назад)" || return 0
  if ((choice == ${#ids[@]})); then
    edit_job new && return 0
  elif ((choice < ${#ids[@]})); then
    id=${ids[choice]}
    choose "${labels[choice]}" "$(tr_text Edit Изменить)" "$(tr_text Delete Удалить)" "$(tr_text Back Назад)" || return 0
    case $choice in
      0) load_job "$id" && edit_job edit && return 0 ;;
      1)
        confirm_word "$(tr_text 'Remove job' 'Удалить задачу') $id" DELETE || return 0
        delete_job "$id" && return 0
        ;;
      *) return 0 ;;
    esac
  else return 0; fi
  status=1
  log error "$(tr_text 'Check schedule, unit files and systemd status.' 'Проверьте расписание, файлы и состояние systemd.')"
  pause_menu
}
