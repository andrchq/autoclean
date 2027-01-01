# autoclean 2.0.0-rc.1

**[Pre-release published on 1 January 2027](https://github.com/andrchq/autoclean/releases/tag/v2.0.0-rc.1)**

Compared with 1.2.2, this candidate changes the command name, installation
layout and rules for starting cleanup. Review existing schedules before
upgrading.

## Start here

Use the [verified installation procedure](docs/operations.md#install-a-specific-build)
in a disposable Linux environment. Start as an ordinary user.

```bash
autoclean --version
autoclean --dry-run --safe
autoclean --analyze --json
autoclean --interactive --lang en
```

Check the inode counts, unknown estimates, skipped actions and exit code.
A preview with a large file listed under `analysis` does not make that file
a deletion target. The interactive menu reviews the plan before asking for
confirmation. Deletion has no undo.

## Migration and compatibility

- Stop and inspect [1.x schedules](docs/operations.md#migrating-from-1x).
  Review old cron jobs and retire `cll` separately. There is no implicit
  task import, self-install or self-update.
- Replace legacy `--yes` invocations with a reviewed action policy. The
  ambiguous flags are rejected. Unused packages and detached volumes remain
  outside the cleanup policy.
- Confirm Bash 4.4+, Python 3.9+, GNU utilities, util-linux and procfs.
  Follow the [compatibility record](docs/verification.md) for the exact
  tested environments. Storage semantics and access permissions matter.
- Check policies against real retention needs. A separate mount, an
  inaccessible file, an unavailable lease or a busy archive can prevent
  cleanup. Automated jobs should treat exit 1 as incomplete and 4 as busy.

## Published files and verification

The [pre-release](https://github.com/andrchq/autoclean/releases/tag/v2.0.0-rc.1)
includes `autoclean-2.0.0-rc.1.tar.gz` and `SHA256SUMS`. The archive contains
a second manifest covering the distributed files, including the
[MIT License](LICENSE). The tag and archive are unsigned. This candidate
ships without DEB or RPM packages.

SHA-256 for the published `autoclean-2.0.0-rc.1.tar.gz` archive

```text
11b88dd39ce5412281c1659ccaab2920766cf19994c638b52c1136f964ed68cd
```

The annotated tag `v2.0.0-rc.1` points to
[commit `013c345`](https://github.com/andrchq/autoclean/commit/013c3452bbf0ef3c03de557cc0408b5d69e69f1c).
The [Linux container tests](https://github.com/andrchq/autoclean/actions/runs/53193058106)
and [archive checks](https://github.com/andrchq/autoclean/actions/runs/53193058035)
passed on that tag. The build job compared two builds, installed the
verified archive, checked a JSON preview and removed the test installation.

To reproduce the published build, run `make dist verify` in a clean checkout
of that tag. The archive includes documentation, so a newer checkout of
`main` can produce a different digest even when `VERSION` is unchanged.
