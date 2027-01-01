#!/bin/bash
work=''
child=''
change_fd=''
distro=unknown
manager=unknown
status=0

tr_text() {
  if [[ $language == ru ]]; then printf '%s' "$2"; else printf '%s' "$1"; fi
}

log() {
  printf 'autoclean [%s] %s\n' "$1" "$2" >&2
}

fatal() {
  local code=$1 reason=$2 hint='' msg
  case $reason in
    mode_conflict) msg=$(tr_text 'Choose only one mode.' 'Выберите один режим.') ;;
    select_actions) msg=$(tr_text 'Select actions explicitly, e.g. --safe.' 'Выберите действия явно, например --safe.') ;;
    consent_required) msg=$(tr_text 'Separate consent required' 'Требуется отдельное согласие') ;;
    unused_consent) msg=$(tr_text 'Consent must match an action with --apply.' 'Согласие должно соответствовать действию с --apply.') ;;
    interactive_only) msg=$(tr_text 'The menu needs a terminal and no preset actions or JSON.' 'Для меню нужен терминал без заранее выбранных действий и JSON.') ;;
    legacy_option) msg=$(tr_text 'Retired option. Review the migration guide.' 'Устаревший флаг. См. инструкцию по переходу.') ;;
    invalid_config) msg=$(tr_text 'Invalid, unreadable or unsafe config.' 'Ошибка в настройках, правах или пути к файлу.') ;;
    missing_value) msg=$(tr_text 'Missing value' 'Не задано значение') ;;
    invalid_value) msg=$(tr_text 'Invalid value' 'Недопустимое значение') ;;
    duplicate_option) msg=$(tr_text 'Duplicate option' 'Повтор параметра') ;;
    unknown_option) msg=$(tr_text 'Unknown option. See --help' 'Неизвестный параметр. См. --help') ;;
    root_required) msg=$(tr_text 'Applying changes requires root.' 'Для внесения изменений нужны права root.') ;;
    busy) msg=$(tr_text 'Another run holds the lock.' 'Другая копия программы удерживает блокировку.') ;;
    dependency) msg=$(tr_text 'Missing requirement' 'Отсутствует зависимость') ;;
    unsafe_runtime) msg=$(tr_text 'Cannot secure the working directory or lock.' 'Не удалось защитить рабочий каталог или блокировку.') ;;
    interrupted) msg=$(tr_text 'Interrupted. Check for partial changes.' 'Прервано. Проверьте уже выполненные изменения.') ;;
    *)
      msg=$(tr_text 'Operation failed' 'Ошибка операции')
      hint=" ($reason)"
      ;;
  esac
  if [[ -n ${3:-} ]]; then printf -v hint ' %q' "$3"; fi
  log error "$msg$hint"
  if $json; then
    # Error codes are constants. Never interpolate shell arguments into JSON.
    printf '{"schema":1,"status":"error","error":"%s","exit_code":%d}\n' "$reason" "$code"
  fi
  exit "$code"
}

require_tools() {
  local tool
  for tool in "$@"; do type -P "$tool" >/dev/null || fatal 3 dependency "$tool"; done
}

fs() {
  python3 -ISB "$base/lib/fs.py" "$@"
}

detect_system() {
  local key value
  distro=unknown
  manager=unknown
  if [[ -r /etc/os-release ]]; then
    while IFS='=' read -r key value; do
      [[ $key == ID ]] || continue
      value=${value%\"}
      value=${value#\"}
      value=${value%\'}
      value=${value#\'}
      [[ $value =~ ^[a-z0-9._-]+$ ]] && distro=$value
      break
    done </etc/os-release
  fi
  case $distro in
    ubuntu | debian) manager=apt ;;
    fedora | almalinux | rocky | rhel | centos) manager=dnf ;;
    arch) manager=pacman ;;
  esac
}

finish() {
  local path
  trap - EXIT INT TERM HUP
  if [[ -n $child ]]; then
    kill -TERM -- "-$child" 2>/dev/null || kill -TERM "$child" 2>/dev/null || :
    wait "$child" 2>/dev/null || :
  fi
  if [[ -n $work && $work == /tmp/autoclean.???????????? && -d $work && ! -L $work ]]; then
    # Buildx initializes its client state even when the daemon has no cache.
    # Remove only its lock and known empty directories. Never recurse.
    if [[ -d $work/buildx && ! -L $work/buildx ]]; then
      rm -f -- "$work/buildx/.lock"
      for path in "$work"/buildx/{activity,defaults,instances} "$work/buildx"; do
        if [[ -d $path && ! -L $path ]]; then rmdir -- "$path" 2>/dev/null || :; fi
      done
    fi
    shopt -s nullglob dotglob
    for path in "$work"/*; do
      if [[ ! -d $path || -L $path ]]; then rm -f -- "$path" || log warning 'Temporary file retained'; fi
    done
    rmdir -- "$work" || log warning 'Temporary directory retained'
  fi
}

begin_session() {
  require_tools python3 flock mktemp stat rm rmdir mkdir realpath setsid timeout env mv cat
  [[ $OSTYPE == linux* && -r /proc/self/mountinfo ]] || fatal 3 dependency 'Linux + procfs'
  python3 -ISB -c 'import sys, fcntl; sys.exit(sys.version_info < (3, 9))' 2>/dev/null || fatal 3 dependency 'Python 3.9+'
  [[ ! -L /tmp && $(stat -c '%u:%a' /tmp) == 0:1777 ]] || fatal 3 unsafe_runtime
  # A worker may redirect its output. Interrupts still belong to the caller.
  exec {caller_out}>&1 {caller_err}>&2
  trap finish EXIT
  trap 'fatal 129 interrupted >&"$caller_out" 2>&"$caller_err"' HUP
  trap 'fatal 130 interrupted >&"$caller_out" 2>&"$caller_err"' INT
  trap 'fatal 143 interrupted >&"$caller_out" 2>&"$caller_err"' TERM
  work=$(mktemp -d -- /tmp/autoclean.XXXXXXXXXXXX) || fatal 3 unsafe_runtime
  detect_system
}

lock_changes() {
  # Coordinate root runs even across distinct copies of the executable.
  [[ -z ${change_fd:-} ]] || return 0
  [[ -d /run && ! -L /run && $(stat -c '%u:%a' /run) == 0:755 ]] || fatal 3 unsafe_runtime
  if [[ ! -d /run/autoclean ]]; then
    mkdir -m 700 -- /run/autoclean 2>/dev/null || [[ -d /run/autoclean ]] || fatal 3 unsafe_runtime
  fi
  [[ ! -L /run/autoclean && $(stat -c '%u:%a' /run/autoclean) == 0:700 ]] || fatal 3 unsafe_runtime
  exec {change_fd}</run/autoclean || fatal 3 unsafe_runtime
  flock -n "$change_fd" || fatal 4 busy
}

# Commands run in a separate session so signals reach the entire worker group.
worker() {
  local rc=0
  setsid -- "$@" <&0 &
  child=$!
  wait "$child" || rc=$?
  child=''
  return "$rc"
}
