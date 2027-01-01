# Changelog

Versions follow [Semantic Versioning](https://semver.org/). Release dates
use UTC.

## [2.0.0-rc.1](https://github.com/andrchq/autoclean/releases/tag/v2.0.0-rc.1) · 2027-01-01 · Pre-release

See the [release notes](RELEASE_NOTES.md) for the upgrade steps and
[verify the archive](docs/operations.md#install-a-specific-build) before installation.

### Breaking changes

- The command is `autoclean`. A complete installation or checkout is required.
  Startup no longer performs installation, self-update or privilege escalation.
- A pipeline defaults to a preview. Cleanup needs `--apply` and a named
  selection. Conflicting modes and legacy destructive options fail closed.
- The old `cll` installation, 1.x tasks and timers require
  [manual migration](docs/operations.md#migrating-from-1x).
- Broad temporary-file removal, active log truncation, package removal and
  Docker system or volume pruning have been retired.
- The runtime requires Linux procfs, Bash 4.4+ and Python 3.9+.

### Added

- The [MIT License](LICENSE) is included in the repository, release archive
  and installed files. Both checksum manifests cover the license.
- English and Russian menu, non-interactive CLI, JSON schema 1, safe
  configuration parsing, exclusions and independent action confirmations.
- Disk and inode counters, non-overlapping directory reports, large-file
  observations, package suggestions and local Docker and Podman reports.
- Separate policy for APT, DNF and pacman archives, a private temporary
  spool, compressed system log rotations, systemd core files, local archived
  journals and age-filtered Docker build cache.
- Local installation, uninstallation, shell completion, manual, preview-only
  scheduler examples and reproducible archives with SHA256 manifests.
- Regression tests, Linux matrix workflows and documented release criteria.

### Fixed

- A later argument cannot turn a preview into deletion. Lost terminal input
  cancels the menu. Signal handling terminates the worker group.
- File checks protect symlinks, hard links, open files, mount boundaries and
  changed identities. Allocated blocks replace logical sizes for estimates.
- Partial operations return a distinct status. Editing or removing a timer
  cancels pending service retries. Mixed-age journal archives are retained.

## 1.2.2 · Previous repository version

[Revision 0de2f8f](https://github.com/andrchq/autoclean/tree/0de2f8f7e540d0ab18cacd9f7f5dc55955620819)
contained a Russian Bash menu, disk audit, cleanup routines and a systemd
scheduler. The [history review](docs/AUDIT.md) lists the earlier commits,
risks and retained workflows.
