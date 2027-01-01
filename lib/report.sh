#!/bin/bash
report_tool() {
  python3 -ISB "$base/lib/report.py" "$@"
}

bytes() {
  local amount=$1 index=0 fraction=0 sign=''
  local -a units=(B KiB MiB GiB TiB PiB EiB)
  if [[ $amount == '?' ]]; then
    printf '?'
    return 0
  fi
  if ((amount < 0)); then
    sign=-
    amount=$((-amount))
  fi
  while ((amount >= 1024 && index < 6)); do
    fraction=$((amount % 1024 * 10 / 1024))
    amount=$((amount / 1024))
    ((index += 1))
  done
  if ((index)); then
    printf '%s%d.%d %s' "$sign" "$amount" "$fraction" "${units[index]}"
  else printf '%s%d B' "$sign" "$amount"; fi
}

label() {
  case $1 in
    cache) tr_text 'Package cache' 'Кэш пакетов' ;;
    tmp) tr_text 'Temp spool' 'Временные' ;;
    logs) tr_text 'Rotated logs' 'Ротации' ;;
    dumps) tr_text 'Core dumps' 'Дампы' ;;
    journal) tr_text 'Journal' 'Журнал' ;;
    docker) tr_text 'Docker build' 'Кэш Docker' ;;
    analyze) tr_text 'Analysis' 'Анализ' ;;
    dry-run) tr_text 'Preview' 'Просмотр' ;;
    apply) tr_text 'Results' 'Результаты' ;;
    before) tr_text 'Before' 'До' ;;
    after) tr_text 'After' 'После' ;;
    directories) tr_text 'Directories by allocated space' 'Каталоги по занятому месту' ;;
    large_files) tr_text 'Large files by size · report only' 'Крупные файлы · только отчёт' ;;
    large_logs) tr_text 'Large system logs · report only' 'Крупные системные логи · только отчёт' ;;
    packages) tr_text 'Possibly unused packages' 'Возможно, ненужные пакеты' ;;
    journal_usage) tr_text 'Journal usage' 'Размер журнала' ;;
    docker_usage) tr_text 'Docker usage' 'Место Docker' ;;
    podman_usage) tr_text 'Podman usage' 'Место Podman' ;;
    planned) tr_text 'planned' 'в плане' ;;
    done | ok) tr_text 'done' 'готово' ;;
    absent) tr_text 'absent' 'нет каталога' ;;
    unavailable) tr_text 'unavailable' 'недоступно' ;;
    empty_or_unavailable) tr_text 'empty or unavailable' 'пусто или недоступно' ;;
    empty) tr_text 'empty' 'пусто' ;;
    excluded) tr_text 'excluded' 'исключено' ;;
    unsupported) tr_text 'unsupported' 'нет поддержки' ;;
    unsafe) tr_text 'unsafe' 'небезопасно' ;;
    partial) tr_text 'incomplete' 'не полностью' ;;
    blocked) tr_text 'blocked' 'заблокировано' ;;
    failed) tr_text 'failed' 'сбой' ;;
    locked) tr_text 'locked' 'занято' ;;
    protected) tr_text 'protected' 'защищено' ;;
    busy_or_unverified) tr_text 'busy or unverifiable' 'занято или не проверено' ;;
    unsafe_or_inaccessible | inaccessible) tr_text 'unsafe or inaccessible' 'небезопасно или нет доступа' ;;
    *) printf '%s' "$1" ;;
  esac
}

cell() {
  local word=$1 spaces=$(($2 - ${#1}))
  ((spaces > 0)) || spaces=1
  printf '%s%*s' "$word" "$spaces" ''
}

action_row() {
  local shade=$reset
  case $2 in failed | blocked | partial | unsafe) shade=$red ;; done) shade=$green ;; planned) shade=$accent ;; esac
  printf '  '
  if ((width >= 65)); then
    cell "$1" 17
    cell "$3" 9
    cell "$4" 14
    cell "$5" 9
    printf '%s%s%s\n' "$shade" "$(label "$2")" "$reset"
  else
    printf '%s  %s%s%s\n' "$1" "$shade" "$(label "$2")" "$reset"
    printf '    %s %s · %s\n' "$(tr_text Files Файлы)" "$3" "$4"
    [[ $mode != apply ]] || printf '    %s %s\n' "$(tr_text Removed Удалено)" "$5"
  fi
}

human_report() {
  local tag a b c d e f word
  header "$(label "$mode")"
  printf '  %s · %s · %s\n' "$distro" "$manager" "$(tr_text 'root filesystem' 'корневой раздел')"
  if [[ $mode != apply ]]; then
    printf '  %s%s%s\n' "$green" "$(tr_text 'Read only. No cleanup.' 'Только просмотр. Без очистки.')" "$reset"
  fi
  if ((EUID != 0)); then
    printf '  %s\n' "$(tr_text 'Unprivileged estimates use metadata only.' 'Без root оценка только по метаданным.')"
  fi
  rule
  if ((width >= 65)); then
    action_row "$(tr_text Action Действие)" "$(tr_text Status Итог)" "$(tr_text Files Файлы)" \
      "$(tr_text Estimate Оценка)" "$(tr_text Removed Удалено)"
  fi
  while IFS=$'\t' read -r tag a b c d e f; do
    case $tag in
      action)
        action_row "$(label "$a")" "$b" "$c" "$(bytes "$d")" "$e"
        case $a in
          docker) word="until=$f" ;;
          *) word="$f $(tr_text 'days' 'дн.')" ;;
        esac
        printf '    %s%s%s\n' "$dim" "$word" "$reset"
        ;;
      skip) printf '    %s · %s\n' "$(label "$a")" "$b" ;;
      truncated)
        if [[ $language == ru ]]; then
          printf '    %sПоказано %s из %s. Выбраны все %s.%s\n' "$red" "$a" "$b" "$b" "$reset"
        else
          printf '    %sShowing %s of %s. Apply covers all %s.%s\n' "$red" "$a" "$b" "$b" "$reset"
        fi
        ;;
      file) printf '    %11s  %s\n' "$(bytes "$a")" "$b" ;;
      estimate)
        rule
        printf '  %s  %s%s%s\n' "$(tr_text 'Estimated file space' 'Оценка по файлам')" "$accent" "$(bytes "$a")" "$reset"
        if ((b)); then printf '  ? %s\n' "$(tr_text 'Service estimates excluded' 'Службы не включены в оценку')"; fi
        ;;
      before | after)
        if [[ $tag == after && $mode != apply ]]; then continue; fi
        printf '  %s · %s %s' "$(label "$tag")" "$(tr_text Free Свободно)" "$(bytes "$a")"
        if ((width >= 52)); then printf ' · '; else printf '\n    '; fi
        printf '%s %s\n' "$(tr_text Used Занято)" "$(bytes "$b")"
        printf '    %s  %s / %s\n' "$(tr_text 'Free inodes' 'Свободно inode')" "$c" "$d"
        ;;
      delta)
        printf '  %s  %s\n' "$(tr_text 'Change in free space' 'Изменение свободного места')" "$(bytes "$a")"
        printf '  %s  %s\n' "$(tr_text 'Unlinked file blocks' 'Блоки удалённых файлов')" "$(bytes "$b")"
        ;;
      section) printf '\n  %s%s%s\n' "$accent" "$(label "$a")" "$reset" ;;
      volume)
        printf '\n  %s · %s\n' "$a" "$(tr_text 'Separate mount · counters only' 'Отдельный раздел · только показатели')"
        printf '    %s %s · %s %s / %s\n' "$(tr_text Free Свободно)" "$(bytes "$b")" \
          "$(tr_text 'Free inodes' 'Свободно inode')" "$c" "$d"
        ;;
      stale) printf '\n  %s %s · %s %s\n' "$(tr_text 'Old temp files' 'Старые временные файлы')" "$a" "$(tr_text 'Unreadable' 'Нет доступа')" "$b" ;;
      probe) printf '\n  %s · %s\n' "$(label "$a")" "$(label "$b")" ;;
      line) printf '    %s\n' "$a" ;;
    esac
  done <"$work/rows"
  if ((status)); then
    printf '\n  %s%s%s\n' "$red" "$(tr_text 'Incomplete. Review failed or blocked steps.' 'Выполнено частично. Проверьте ошибки и пропуски.')" "$reset"
  fi
}

render_report() {
  local code=3
  [[ $mode != apply ]] || code=1
  report_tool snapshot >"$work/after" || fatal "$code" snapshot
  report_tool collect "$work" "$version" "$mode" "$distro" "$manager" "$status" "$limit" \
    >"$work/summary" || fatal "$code" report
  if $json; then
    cat -- "$work/summary" || exit 1
  else
    report_tool rows <"$work/summary" >"$work/rows" || fatal "$code" report
    human_report
  fi
}
