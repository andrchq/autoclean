#!/bin/bash -p
# Compatibility entry point for an existing checkout, never an installer.
set -uo pipefail
if [[ -z ${BASH_SOURCE[0]:-} ]]; then
  printf '%s\n' 'Download and verify the full autoclean release first.' >&2
  exit 2
fi
script=$(/usr/bin/realpath -e -- "${BASH_SOURCE[0]}") || exit 3
exec /bin/bash -p "${script%/*}/autoclean" "$@"
