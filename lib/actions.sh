#!/bin/bash
# Keep all command arguments in arrays. External tools get neither a caller's
# container context nor any credentials, plug-in paths or shell startup files.
clean_env=(env -i "PATH=/usr/sbin:/usr/bin:/sbin:/bin" "HOME=$work" LC_ALL=C)
docker_cli=("${clean_env[@]}" docker --host unix:///run/docker.sock --config "$work")
plan_args=()
docker_age=168h

local_socket() {
  [[ -S $1 && ! -L $1 && $(stat -c '%u' "$1") == "$2" && $(realpath -e -- "$1") == "$1" ]]
}

prepare_external() {
  local action state policy
  : >"$work/external" || fatal 3 write_plan
  for action in "${actions[@]}"; do
    state=planned
    case $action in
      docker)
        policy=$docker_age
        if ((${#excludes[@]})); then
          state=excluded
        elif ! type -P docker >/dev/null || [[ ! -S /run/docker.sock ]]; then
          state=unavailable
        elif ! local_socket /run/docker.sock 0; then
          state=unsafe
        elif ! worker timeout -k 2 15 "${docker_cli[@]}" info --format '{{.ServerVersion}}' >/dev/null 2>&1; then
          state=unavailable
        fi
        ;;
      *) continue ;;
    esac
    case $state in unavailable | unsafe) status=1 ;; esac
    printf '%s\t%s\t%s\n' "$action" "$state" "$policy" >>"$work/external" || fatal 3 write_plan
  done
}

external_command() {
  case $1 in
    docker)
      local_socket /run/docker.sock 0 || return 1
      worker timeout -k 5 300 "${docker_cli[@]}" builder prune --filter "until=$docker_age" --force
      ;;
    *) return 1 ;;
  esac
}

apply_external() {
  local action state policy
  : >"$work/outcomes" || fatal 1 write_result
  while IFS=$'\t' read -r action state policy; do
    if [[ $state == planned ]]; then
      if ((status != 0)); then
        state=blocked
      elif external_command "$action" </dev/null >/dev/null 2>&1; then
        state=done
      else
        state=failed
        status=1
        log error "$(tr_text 'Failed. Inspect the service logs' 'Сбой. Проверьте журнал службы') ($action)"
      fi
    fi
    printf '%s\t%s\t%s\n' "$action" "$state" "$policy" >>"$work/outcomes" || fatal 1 write_result
  done <"$work/external"
  mv -fT -- "$work/outcomes" "$work/external" || fatal 1 write_result
}

probe() {
  local name=$1 state
  shift
  if (($# == 0)) || ! type -P "$1" >/dev/null; then
    state=unavailable
  elif worker timeout -k 2 30 "${clean_env[@]}" "$@" </dev/null >"$work/$name" 2>/dev/null; then
    state=ok
  elif [[ $name == packages && $manager == pacman && ! -s $work/$name ]]; then
    state=empty_or_unavailable
  else
    state=failed
    status=1
  fi
  printf '%s\t%s\n' "$name" "$state" >>"$work/probes" || fatal 3 write_result
}

inspect_services() {
  local podman_socket=/run/podman/podman.sock
  : >"$work/probes" || fatal 3 write_result
  case $manager in
    apt) probe packages apt-get --simulate -o Debug::NoLocking=1 autoremove ;;
    dnf) probe packages dnf --cacheonly --noplugins -q '--disablerepo=*' --setopt="logdir=$work" repoquery --unneeded ;;
    pacman) probe packages pacman -Qdtq ;;
    *) probe packages ;;
  esac
  probe journal_usage journalctl --disk-usage --no-pager
  if local_socket /run/docker.sock 0; then
    probe docker_usage docker --host unix:///run/docker.sock --config "$work" system df
  else probe docker_usage; fi
  if ((EUID != 0)); then podman_socket="/run/user/$EUID/podman/podman.sock"; fi
  if local_socket "$podman_socket" "$EUID"; then
    probe podman_usage podman --remote --url="unix://$podman_socket" system df
  else probe podman_usage; fi
}

prepare_plan() {
  local selected rc=0
  status=0
  progress 1 "$(tr_text 'Checking filesystem and selected actions' 'Проверка диска и выбранных действий')"
  report_tool snapshot >"$work/before" || fatal 3 snapshot
  selected=$(
    IFS=,
    printf '%s' "${actions[*]}"
  )
  plan_args=("$selected" "$manager" "$cache_days" "$tmp_days" "$log_days" "$dump_days" "${journal_age%d}" "${excludes[@]}")
  worker python3 -ISB "$base/lib/fs.py" plan "${plan_args[@]}" >"$work/plan" || rc=$?
  if ((rc == 1)); then status=1; elif ((rc != 0)); then fatal 3 plan; fi
  prepare_external
}

analyze() {
  local rc=0
  progress 2 "$(tr_text 'Ranking directories and files' 'Поиск крупных каталогов и файлов')"
  worker python3 -ISB "$base/lib/report.py" survey "$large_size" "$log_size" "$tmp_days" "$limit" \
    "${excludes[@]}" >"$work/survey" || rc=$?
  if ((rc == 1)); then status=1; elif ((rc != 0)); then fatal 3 survey; fi
  progress 3 "$(tr_text 'Checking packages and local services' 'Проверка пакетов и локальных служб')"
  inspect_services
}

execute_plan() {
  local rc=0
  # A failed preflight blocks the entire run. Never broaden a saved plan.
  if ((status == 0)); then
    progress 2 "$(tr_text 'Rechecking file identities and leases' 'Повторная проверка файлов и занятости')"
    worker python3 -ISB "$base/lib/fs.py" apply "${plan_args[@]}" <"$work/plan" >"$work/result" || rc=$?
    if ((rc == 1)); then status=1; elif ((rc != 0)); then fatal 1 partial_apply; fi
  else
    printf '{}\n' >"$work/result" || fatal 1 write_result
  fi
  progress 3 "$(tr_text 'Checking service actions' 'Проверка действий служб')"
  apply_external
}

run_session() {
  [[ $mode != apply ]] || lock_changes
  prepare_plan
  case $mode in
    analyze) analyze ;;
    apply) execute_plan ;;
  esac
  render_report
}
