#!/bin/bash
language=en
mode=''
config=''
json=false
color=true
[[ -z ${NO_COLOR+x} ]] || color=false
cache_days=30
tmp_days=14
log_days=30
dump_days=30
journal_age=30d
large_size=500M
log_size=100M
limit=10
actions=()
excludes=()
declare -A consents=()

usage() {
  printf 'autoclean %s\n' "$version"
  if [[ $language == ru ]]; then
    cat <<'HELP'
Использование: autoclean [РЕЖИМ] [ДЕЙСТВИЯ] [ПАРАМЕТРЫ]
Без аргументов — меню в терминале или просмотр плана в канале.
  --analyze, --audit    Диск, inode, крупные файлы и пакеты. Только отчёт
  --dry-run             Показать план и оценку без удаления (по умолчанию)
  --interactive         Меню со стрелками и Enter
  --apply               Выполнить явно выбранные действия. Отмены нет

  --safe                Кэш пакетов и выделенные временные файлы
  --cache               Старые архивы пакетов
  --tmp                 Только *.tmp в /var/tmp/autoclean-expired
  --rotated-logs        Сжатые ротации системных логов (+ --confirm-logs)
  --crash-dumps         Старые дампы systemd (+ --confirm-dumps)
  --journal             Архивы локального journal (+ --confirm-journal)
  --docker-builder      Старый кэш сборки Docker (+ --confirm-docker)
Для действий в скобках нужно отдельное согласие при --apply.

  --config ФАЙЛ         Читать настройки как данные
  --exclude ПУТЬ        Исключить абсолютный путь и вложения, можно повторять
  --lang en|ru          Выбрать язык интерфейса
  --no-color            Без цветового оформления (также NO_COLOR)
  --json                Один JSON-документ в stdout без меню
  --help, -h            Справка
  --version, -v         Версия
HELP
  else
    cat <<'HELP'
Usage: autoclean [MODE] [ACTIONS] [OPTIONS]
With no arguments, open the menu on a terminal or preview in a pipeline.
  --analyze, --audit    Inspect disk, inodes, large files and packages
  --dry-run             Preview actions and estimated bytes (default)
  --interactive         Open the arrow-key menu
  --apply               Run explicitly selected actions. No undo

  --safe                Select both --cache and --tmp
  --cache               Old package archives
  --tmp                 Only *.tmp in /var/tmp/autoclean-expired
  --rotated-logs        Compressed system rotations (+ --confirm-logs)
  --crash-dumps         Old systemd core dumps (+ --confirm-dumps)
  --journal             Local journal archives (+ --confirm-journal)
  --docker-builder      Old Docker build cache (+ --confirm-docker)
Flags in parentheses are required separately with --apply.

  --config FILE         Read settings as data
  --exclude PATH        Skip an absolute path and its descendants. Repeatable
  --lang en|ru          Set the display language
  --no-color            Disable colors (also honors NO_COLOR)
  --json                Write one JSON document to stdout without a menu
  --help, -h            Show this help
  --version, -v         Show version
HELP
  fi
  cat <<HELP

  --cache-age-days N ($cache_days)      --tmp-age-days N ($tmp_days)
  --rotated-log-age-days N ($log_days) --dump-age-days N ($dump_days)
  --journal-max-age Nd ($journal_age)    --large-file-limit N ($limit)
  --min-large-size SIZE ($large_size)    --active-log-min-size SIZE ($log_size)

  autoclean --dry-run --safe
  autoclean --analyze --json
  autoclean --dry-run --journal --journal-max-age 60d
HELP
}

# Bound numeric inputs before arithmetic evaluation.
setting() {
  local key=$1 val=$2
  case $key in
    lang)
      [[ $val == en || $val == ru ]] || return 1
      language=$val
      ;;
    no_color)
      [[ $val == true || $val == false ]] || return 1
      if [[ $val == true ]]; then color=false; fi
      ;;
    exclude)
      [[ $val == /* && $val != *[[:cntrl:]]* && $val != */../* && $val != */.. ]] || return 1
      ((${#excludes[@]} < 128)) || return 1
      val=$(realpath -ms -- "$val") || return 1
      excludes+=("$val")
      ;;
    cache_age_days | tmp_age_days | rotated_log_age_days | dump_age_days)
      [[ $val =~ ^[1-9][0-9]{0,3}$ ]] && ((val <= 3650)) || return 1
      case $key in
        cache_age_days) cache_days=$val ;;
        tmp_age_days) tmp_days=$val ;;
        rotated_log_age_days) log_days=$val ;;
        dump_age_days) dump_days=$val ;;
      esac
      ;;
    journal_max_age)
      [[ $val =~ ^[1-9][0-9]{0,3}d$ ]] && ((${val%d} <= 3650)) || return 1
      journal_age=$val
      ;;
    large_file_limit)
      [[ $val =~ ^[1-9][0-9]?$|^100$ ]] || return 1
      limit=$val
      ;;
    min_large_size | active_log_min_size)
      [[ $val =~ ^[1-9][0-9]{0,5}[kKMGT]$ ]] || return 1
      if [[ $key == min_large_size ]]; then large_size=$val; else log_size=$val; fi
      ;;
    *) return 1 ;;
  esac
}

read_config() {
  local data line key value
  local -A seen=()
  data=$(fs config "$1") || return 1
  while IFS= read -r line; do
    [[ -z $line || $line == '#'* ]] && continue
    [[ $line =~ ^([a-z_]+)=(.+)$ ]] || return 1
    key=${BASH_REMATCH[1]}
    value=${BASH_REMATCH[2]}
    [[ $key == exclude || -z ${seen[$key]+x} ]] || return 1
    seen[$key]=1
    setting "$key" "$value" || return 1
  done <<<"$data"
}

select_action() {
  local a
  for a in "${actions[@]}"; do [[ $a != "$1" ]] || return 0; done
  actions+=("$1")
}

set_mode() {
  [[ -z $mode || $mode == "$1" ]] || fatal 2 mode_conflict
  mode=$1
}

check_consent() {
  local a
  for a in "${actions[@]}"; do
    case $a in
      logs | dumps | journal | docker)
        [[ ${consents[$a]:-} == yes ]] || fatal 2 consent_required "--confirm-$a"
        unset 'consents[$a]'
        ;;
    esac
  done
  ((${#consents[@]} == 0)) || fatal 2 unused_consent
}

parse_cli() {
  local opt arg key
  local -a settings=()
  local -A seen=()
  for opt in "$@"; do
    [[ $opt != --json ]] || json=true
  done
  if (($# == 0)) && [[ -t 0 && -t 1 ]]; then mode=interactive; fi
  while (($#)); do
    opt=$1
    shift
    case $opt in
      --version | -v) set_mode version ;;
      --help | -h) set_mode help ;;
      --analyze | --audit) set_mode analyze ;;
      --dry-run | --interactive | --apply) set_mode "${opt#--}" ;;
      --safe)
        select_action cache
        select_action tmp
        ;;
      --cache | --tmp | --journal) select_action "${opt#--}" ;;
      --rotated-logs) select_action logs ;;
      --crash-dumps) select_action dumps ;;
      --docker-builder) select_action docker ;;
      --confirm-logs | --confirm-dumps | --confirm-docker | --confirm-journal)
        consents[${opt#--confirm-}]=yes
        ;;
      --no-color) color=false ;;
      --json)
        json=true
        color=false
        ;;
      --config | --lang | --exclude | --cache-age-days | --tmp-age-days | --rotated-log-age-days | --dump-age-days | --journal-max-age | --min-large-size | --active-log-min-size | --large-file-limit)
        [[ -n ${1:-} && $1 != --* ]] || fatal 2 missing_value "$opt"
        arg=$1
        shift
        key=${opt#--}
        key=${key//-/_}
        [[ $key == exclude || -z ${seen[$key]+x} ]] || fatal 2 duplicate_option "$opt"
        seen[$key]=1
        case $key in
          config) config=$arg ;;
          lang)
            setting lang "$arg" || fatal 2 invalid_value "$opt"
            settings+=("lang=$arg")
            ;;
          *) settings+=("$key=$arg") ;;
        esac
        ;;
      --yes | --scheduled-task | --truncate-logs | --autoremove | --docker | --docker-volumes)
        fatal 2 legacy_option "$opt"
        ;;
      *) fatal 2 unknown_option "$opt" ;;
    esac
  done
  mode=${mode:-dry-run}
  if [[ $mode == interactive ]]; then
    [[ -t 0 && -t 1 && $json == false && ${#actions[@]} == 0 ]] || fatal 2 interactive_only
  fi
  if [[ $mode == apply ]]; then
    ((${#actions[@]})) || fatal 2 select_actions
    check_consent
    ((EUID == 0)) || fatal 3 root_required
  elif ((${#consents[@]})); then
    fatal 2 unused_consent
  fi
  if [[ -n $config ]]; then
    require_tools python3 realpath
    read_config "$config" || fatal 2 invalid_config
  fi
  for arg in "${settings[@]}"; do
    key=${arg%%=*}
    setting "$key" "${arg#*=}" || fatal 2 invalid_value "--${key//_/-}"
  done
  if ((${#actions[@]} == 0)); then actions=(cache tmp); fi
}
