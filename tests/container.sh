#!/bin/bash
# Called inside an ephemeral image. No package or service cleanup is run here.
set -euo pipefail
export LC_ALL=C.UTF-8
make test
home=$(mktemp -d)
chown 65534:65534 "$home"
setpriv --reuid=65534 --regid=65534 --clear-groups \
  env HOME="$home" bats --tap tests/cli.bats tests/install.bats
