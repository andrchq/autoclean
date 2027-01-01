# autoclean 2.0.0-rc.1

**Unpublished candidate for administrator testing.** The previous script
identified itself as 1.2.2. Version 2 changes the execution contract, command
name and installation layout. The prerelease suffix leaves room for operator
feedback and further checks before a stable release.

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

## Candidate files

`make dist verify` produces `dist/autoclean-2.0.0-rc.1.tar.gz` and
`dist/SHA256SUMS` from a checkout. The archive has a second manifest
covering the distributed files, including the [MIT License](LICENSE).
Pull requests verify repeat builds, installation and the installed license
without uploading artifacts. Tag and manual runs also store workflow
artifacts. The workflow never publishes a GitHub release.

Before publication, check attribution for any reused material, enable private
reporting, run the hosted workflows on the exact candidate revision and
review the migration and data-loss boundaries. Publish a trusted digest
through an independent channel. No signed release or distribution package
is offered with this candidate.
