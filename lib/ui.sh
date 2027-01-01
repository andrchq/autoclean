#!/bin/bash
init_display() {
  accent='' dim='' green='' red='' reset=''
  width=80
  start_cursor=0
  if [[ -t 1 && ${TERM:-dumb} != dumb ]]; then
    if $color; then
      accent=$'\e[1;36m' green=$'\e[32m' dim=$'\e[2m' red=$'\e[1;31m' reset=$'\e[0m'
    fi
    resize
  fi
}

resize() {
  local rows cols
  if read -r rows cols < <(stty size 2>/dev/null) && [[ $cols =~ ^[1-9][0-9]{0,3}$ ]]; then
    width=$cols
    ((width <= 88)) || width=88
  fi
}

rule() {
  local line
  printf -v line '%*s' "$width" ''
  printf '%s%s%s\n' "$dim" "${line// /─}" "$reset"
}

header() {
  printf '\n  %sautoclean%s' "$accent" "$reset"
  if ((width >= 48)); then printf '  %s%s%s' "$dim" "$version" "$reset"; fi
  printf '  ·  %s\n' "$1"
  rule
}

meter() {
  local title=$1 total=$2 free=$3 remaining=$4 tone=$green length=22 used percent full rest
  ((total > 0 && free >= 0 && free <= total)) || return 0
  percent=$(((total - free) * 100 / total))
  if ((percent >= 90)); then tone=$red; fi
  printf '  '
  cell "$title" 9
  if ((width >= 62)); then
    used=$((percent * length / 100))
    printf -v full '%*s' "$used" ''
    printf -v rest '%*s' "$((length - used))" ''
    printf '%s%s%s%s%s%s ' "$tone" "${full// /━}" "$reset" "$dim" "${rest// /─}" "$reset"
  fi
  printf '%3d%%   %s %s\n' "$percent" "$remaining" "$(tr_text free свободно)"
}

capacity() {
  local size blocks available files free
  read -r size blocks available files free < <(stat -f -c '%S %b %a %c %d' /) || return 0
  printf '  %s/  ·  %s  ·  %s%s\n\n' "$dim" "$distro" "$manager" "$reset"
  meter "$(tr_text Disk Диск)" "$blocks" "$available" "$(bytes "$((available * size))")"
  meter Inodes "$files" "$free" "$free"
  printf '\n'
}

progress() {
  if [[ -t 2 && $json == false ]]; then
    printf '  %s[%d]%s %s\n' "$accent" "$1" "$reset" "$2" >&2
  fi
}

clear_display() {
  resize
  [[ ${TERM:-dumb} == dumb ]] || printf '\e[H\e[2J'
}

read_key() {
  local key sequence
  IFS= read -rsn1 key || exit "$((status ? status : previous))"
  case $key in
    $'\e')
      if ! IFS= read -rsn2 -t 0.4 sequence; then
        key=back
        return
      fi
      case $sequence in
        '[A' | OA) key=up ;;
        '[B' | OB) key=down ;;
        *) key=back ;;
      esac
      ;;
    k) key=up ;;
    j) key=down ;;
    q | Q) key=back ;;
    '' | $'\r' | ' ') key=enter ;;
  esac
  pressed=$key
}

pause_menu() {
  printf '\n  %s ' "$(tr_text 'Enter to return' 'Enter для возврата')"
  IFS= read -r _ || exit "$((status ? status : previous))"
}

choose() {
  local title=$1 i entry
  shift
  local -a entries=("$@")
  choice=${start_cursor:-0}
  start_cursor=0
  while :; do
    clear_display
    header "$title"
    if [[ $title == Maintenance || $title == Обслуживание ]]; then capacity; fi
    printf '  %s%s%s\n\n' "$dim" "$(tr_text '↑/↓ Move   Enter Select   q Back' '↑/↓ Выбор   Enter ОК   q Назад')" "$reset"
    for i in "${!entries[@]}"; do
      entry=${entries[i]}
      if ((i == choice)); then
        printf '  %s› %s%s\n' "$accent" "$entry" "$reset"
      else printf '    %s\n' "$entry"; fi
    done
    printf '\n'
    if [[ $title == Maintenance || $title == Обслуживание ]]; then
      printf '  %s%s%s\n' "$green" "$(tr_text 'Review the plan before any changes.' 'Перед изменениями проверьте план.')" "$reset"
    fi
    pressed=back
    read_key
    case $pressed in
      up) choice=$(((choice + $# - 1) % $#)) ;;
      down) choice=$(((choice + 1) % $#)) ;;
      enter) return 0 ;;
      back) return 1 ;;
    esac
  done
}

confirm_word() {
  local reply
  printf '\n  %s%s%s\n  %s %s > ' "$red" "$1" "$reset" "$(tr_text 'Type' 'Введите')" "$2"
  IFS= read -r reply && [[ $reply == "$2" ]]
}

choose_actions() {
  local i a
  local -a names=(cache tmp logs dumps journal docker) entries=()
  local -A selected=([cache]=1 [tmp]=1)
  local -a descriptions=(
    "$(tr_text 'Old package archives' 'Старые архивы пакетов')"
    "$(tr_text 'Dedicated temp spool' 'Выделенные временные файлы')"
    "$(tr_text 'Compressed log rotations' 'Сжатые ротации логов')"
    "$(tr_text 'Systemd core dumps' 'Дампы systemd')"
    "$(tr_text 'Journal archives' 'Архивы журнала')"
    "$(tr_text 'Docker build cache' 'Кэш сборки Docker')"
  )
  while :; do
    entries=()
    for i in "${!names[@]}"; do
      a=${names[i]}
      if [[ ${selected[$a]:-} == 1 ]]; then
        entries+=("[x] ${descriptions[i]}")
      else entries+=("[ ] ${descriptions[i]}"); fi
    done
    choose "$(tr_text 'Select actions' 'Выберите действия')" "${entries[@]}" \
      "$(tr_text 'Review selection' 'Посмотреть план')" "$(tr_text Back Назад)" || return 1
    if ((choice == ${#names[@]})); then
      actions=()
      for a in "${names[@]}"; do
        [[ ${selected[$a]:-} != 1 ]] || actions+=("$a")
      done
      if ((${#actions[@]})); then return 0; fi
    elif ((choice > ${#names[@]})); then
      return 1
    else
      a=${names[choice]}
      start_cursor=$choice
      selected[$a]=$((1 - ${selected[$a]:-0}))
    fi
  done
}

review_selection() {
  local a
  choose_actions || return 0
  mode=dry-run
  clear_display
  prepare_plan
  render_report
  if ((status != 0 || EUID != 0)); then
    if ((EUID != 0)); then log info "$(tr_text 'Preview only without root' 'Без root доступен только просмотр')"; fi
    pause_menu
    return 0
  fi
  for a in "${actions[@]}"; do
    case $a in
      logs | dumps | journal | docker)
        confirm_word "$(label "$a") · $(tr_text 'permanent deletion' 'безвозвратное удаление')" "${a^^}" || return 0
        ;;
    esac
  done
  confirm_word "$(tr_text 'Apply this plan? Deleted data cannot be restored.' 'Выполнить план? Восстановление не предусмотрено.')" APPLY || return 0
  mode=apply
  lock_changes
  execute_plan
  render_report
  pause_menu
}

menu() {
  local previous=0
  while choose "$(tr_text 'Maintenance' 'Обслуживание')" \
    "$(tr_text 'Analyze disk and inodes' 'Анализ диска и inode')" \
    "$(tr_text 'Preview safe actions' 'Просмотр безопасных действий')" \
    "$(tr_text 'Select and review cleanup' 'Выбор действий и очистка')" \
    "$(tr_text 'Scheduled jobs' 'Задачи по расписанию')" \
    "$(tr_text 'Exit' 'Выход')"; do
    case $choice in
      0 | 1)
        if ((choice == 0)); then mode=analyze; else mode=dry-run; fi
        actions=(cache tmp)
        clear_display
        run_session
        pause_menu
        ;;
      2) review_selection ;;
      3) schedule_menu ;;
      *) break ;;
    esac
    if ((status)); then previous=$status; fi
  done
  status=$previous
}
