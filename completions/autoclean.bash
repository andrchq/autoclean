#!/bin/bash
_autoclean_complete() {
  local cur=${COMP_WORDS[COMP_CWORD]} prev=${COMP_WORDS[COMP_CWORD - 1]} options
  case $prev in
    --config | --exclude)
      compopt -o filenames
      mapfile -t COMPREPLY < <(compgen -f -- "$cur")
      return
      ;;
    --lang) options='en ru' ;;
    --cache-age-days | --tmp-age-days | --rotated-log-age-days | --dump-age-days | --large-file-limit) options='7 14 30 60 90' ;;
    --journal-max-age) options='7d 14d 30d 60d 90d' ;;
    --active-log-min-size | --min-large-size) options='100M 500M 1G' ;;
    *) options='--help --version --analyze --audit --dry-run --safe --interactive --json --no-color --config --lang --exclude --cache --tmp --journal --docker-builder --rotated-logs --crash-dumps --apply --confirm-journal --confirm-docker --confirm-logs --confirm-dumps --cache-age-days --tmp-age-days --rotated-log-age-days --dump-age-days --journal-max-age --min-large-size --active-log-min-size --large-file-limit' ;;
  esac
  mapfile -t COMPREPLY < <(compgen -W "$options" -- "$cur")
}
complete -F _autoclean_complete autoclean
