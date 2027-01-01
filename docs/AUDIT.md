# Safety review and remediation

This is a static review of [commit `0de2f8f`](https://github.com/andrchq/autoclean/tree/0de2f8f7e540d0ab18cacd9f7f5dc55955620819).
The findings and line numbers describe 1.2.2. No cleanup or installation was
run to assess the old code. The [remediation record](#remediation-in-200-rc1)
and [verification notes](verification.md) describe the candidate.

## Scope and history

The local history through that commit contains 11 commits, 22 distinct file
blobs and three paths. The final tree has a Russian README, a 1,841-line Bash
program and one scheduler test. No release tags were present locally.

| Commits | Changes relevant to the review |
| --- | --- |
| `e1432bf` | Initial script, version 1.1.0, with menu, audit and cleanup |
| `f05f0a3`, `6903372` | Background operations, error capture, last result and branding |
| `c0511a7`, `7456455`, `610f958` | Instructions switched to the moving main branch, then the script gained self-installation, updates and sudo |
| `c497598`, `fae789f` | Correct return status for disabled actions and a menu exit |
| `5af9bba` | Task files, calendar timers, interactive scheduling and a test using stubs |
| `9d7caa4`, `0de2f8f` | Expanded removal of log rotations and reporting of large logs |

### Provenance and privacy

All 11 commits name `andrchq` as author and committer. The first commit
already contains a substantial script. The [UI comment](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L877-L879)
references the visual style of a companion script called `autosettings`.
Through 1.2.2, the history contained no license file, license headers,
vendored dependency tree or explicit third-party notices. Git attribution
alone cannot establish authorship of every part of the initial import.
The owner approved the [MIT License](../LICENSE) for this candidate.
The installer and archive include the notice in their checksum manifests.
Bash, GNU utilities, package managers and Docker are invoked externally.
The archive does not bundle these programs.

The review checked all 22 blobs and commit messages for common token
prefixes, private key headers, credential assignments, credentials in URLs,
public keys, email addresses, IPv4 addresses, local user paths and long
high-entropy strings. No matching secrets were found. Git author metadata
includes a contact address. Review its visibility before publication.
This check cannot rule out every secret or cover untracked files, external
services, deleted refs or other clones.

## P0 — prevent unintended privileged changes

1. **Installation during inspection.** The [documented installer](https://github.com/andrchq/autoclean/blob/0de2f8f/README.md#L54-L68)
   executes a moving branch with elevated privileges. The [startup path](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L232-L341)
   runs before audit and scheduled dispatch. A shebang and version string
   can pass its validation. Even a preview can replace and execute the
   installed command. Separate installation and updates from runtime, verify
   a pinned artifact against a trusted digest and allow unprivileged analysis.
2. **Preview can turn into execution.** [Parsing](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L179-L225)
   lets a later `--yes` cancel `--dry-run`. [Scheduled mode](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L869-L875)
   forces execution and [takes precedence over audit](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L1831-L1841).
   Reject conflicting modes in either order. Never silently migrate a legacy
   task to a destructive action. Treat lost [terminal input](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L899-L917)
   as cancellation. A failed read previously counted as Enter.
3. **Broad deletion in shared trees.** [Default selections](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L45-L64)
   include [all regular files in dump directories, aged files and symlinks
   in shared temporary trees and broad suffixes under log directories](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L495-L542).
   Modification time cannot establish that an application has finished
   using a file. The [removal helpers](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L432-L450)
   re-open paths after discovery. A writable parent may change between
   discovery and removal. `-xdev` alone misses same-device bind mounts.
   Keep ambiguous files in reports only. Restrict changes to well-defined
   targets, check ancestors, mounts, exclusions and identity, and skip
   anything whose safety cannot be established.
4. **Predictable log creation.** The [error log](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L362-L377)
   in shared temporary space uses a timestamp, PID and truncating redirection.
   A restrictive umask does not validate an existing file or link. Prefer
   standard error and private temporary storage created exclusively. Release
   resources on interruption and keep sensitive output out of routine logs.

## P1 — make scope and results reliable

| Evidence at 1.2.2 | Risk and proposed action |
| --- | --- |
| [Package and journal actions](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L452-L493), [log and Docker actions](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L544-L584) | Optional purge, forced volume pruning, removal of stopped containers and active log truncation can lose persistent state. Detect the native package backend, restrict cache actions and require separate consent for retention changes. Keep packages, volumes and live files outside automatic deletion. |
| [Task storage and activation](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L717-L867) | Settings are parsed as data, but duplicate keys overwrite earlier ones and a regular-file check follows links. Unit writes and service commands can partially succeed. Validate ownership and permissions, reject ambiguous inputs, serialize changes and report partial results. |
| [Command execution](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L379-L430), [summary](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L1755-L1829) | A failed action can increment warnings while the overall exit code stays zero. Background workers lack coordinated signal handling. Prevent overlapping runs, propagate failures and distinguish unavailable, skipped, failed and successful actions. |
| [Estimate](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L1581-L1649) | Logical byte counts inflate estimates for sparse files and repeated hard links. The scan counts active logs and entire caches, and uses temporary-file age for journals. Derive a single plan from selected actions, count eligible allocated blocks once and label uncertain amounts. Report filesystem changes separately from estimates. |
| [Large-file scan](https://github.com/andrchq/autoclean/blob/0de2f8f/cleanup-server.sh#L1724-L1753), [README scope](https://github.com/andrchq/autoclean/blob/0de2f8f/README.md#L7-L12) | The scan may include home directories on the root filesystem. Newline-delimited paths break records and raw control characters can distort output. Bound scan scope and result size, preserve file boundaries, escape display data and report incomplete scans. |

## P2 — preserve useful workflows and test them

Retain arrow-key selection, Enter, a visible way back, read-only large-file
reports, cache inspection, journal retention controls, before/after statistics
and daily, weekly and monthly schedules. Provide a migration path for
`cll` users and review existing timers before switching executables.

The [scheduler test](https://github.com/andrchq/autoclean/blob/0de2f8f/tests/test_scheduler.sh#L7-L32)
isolates its files and substitutes commands for installation, permissions
and systemd. It cannot verify real ownership or a working timer on Linux.
It also [assumes systemd is absent](https://github.com/andrchq/autoclean/blob/0de2f8f/tests/test_scheduler.sh#L82-L90).
On the original blobs, ShellCheck 0.11.0 in Bash mode produced no findings
for the main script and two SC2034 warnings for the test. Both files differed
from shfmt 3.13.1 with `-ln bash -i 2 -ci`.

Separate policy, action execution and presentation. Check dependencies before
changes. Test unprivileged operation, CLI conflicts, interrupted commands,
invalid configurations, missing tools, repeated runs, adversarial paths,
untouched data and installation from the actual archive. Confine removal
tests to disposable fixtures or isolated machines. Record each distribution
and version tested before making support claims.

## Remediation in 2.0.0-rc.1

| Priority | Change | Evidence |
| --- | --- | --- |
| P0 | Split installation from execution. Remove automatic downloads, privileged restarts and the ability of a later argument to override a preview. Reject old scheduled-task input. | CLI conflict, legacy flag, version and unprivileged Bats checks. |
| P0 | Replace general temporary and log sweeps with fixed, direct-child policies. Validate directory components, mount IDs, file identity, ownership, age, names, format and lease availability. | Filesystem fixtures, a same-device bind mount and real package files in offline guests. |
| P0 | Use a private random working directory, scoped file removal, inherited output descriptors and signal-aware worker sessions. | Interrupted worker, released lock, preserved JSON and clean Buildx scratch directory. |
| P1 | Make package suggestions read-only. Exclude volume, image and container removal. Require action-specific confirmation. | Real local Docker runs with and without Buildx, active and stopped containers, checksummed Docker and Podman volumes. |
| P1 | Validate timer pairs, stage updates, keep custom policies out of built-in apply jobs and stop pending service retries before edits. | Scheduler Bats cases, systemd activation and actual calendar events. |
| P1 | Use allocated blocks for file estimates and separate measured capacity changes. Report unknown Docker savings, failures, skipped items and blocked steps. | Sparse-file, repeated-action and partial-execution regressions, JSON checks and a separate tmpfs mount. |
| P2 | Retain keyboard navigation, daily and calendar schedules, large log and disk reports. Add English and Russian interfaces, documented exit codes, an installer and a repeatable release build. | Pseudo-terminal checks, installation fixtures, man page, checksums and workflow definitions. |

Two live experiments changed the implementation. A generic time-based journal
vacuum dropped a mixed-age archive. The candidate now checks individual
archived system journals and their last record. A queued systemd retry
outlived a timer edit. Edits and deletions now stop the corresponding
service as well. See the [integration results](verification.md#safety-and-integration-checks).

### Remaining risks and decisions

- Privileged concurrent changes, arbitrary filesystem semantics and a
  compromised local service are outside the [trust model](../SECURITY.md#trust-boundaries).
  There is no transactional rollback for removed data. The last identity
  check and unlink are distinct kernel operations.
- Per-file checks and archive inspection add I/O. The directory survey
  bounds ranked output and recursion depth. Its runtime still depends on
  the number of entries. Measure it on representative disposable copies
  before choosing a timer frequency.
- The runtime uses Bash for the CLI, policies, control flow and service
  calls. Python's standard library handles descriptor-relative operations,
  Linux leases, traversal and JSON. These operations need stronger file
  handling and serialization than text-based shell pipelines provide.
- Native DEB and RPM packages are deferred. The staged installer supports
  `DESTDIR`, but distribution packages need correct
  dependency mappings, a package-owned layout under `/usr`, matching unit
  paths and package-manager upgrade/removal tests. A package must not let
  the standalone uninstaller remove package-owned files. The portable
  candidate archive avoids conflicting ownership during this evaluation.
- Check attribution for reused material and verify the private reporting
  channel before a release. A clean secret scan does not prove the absence
  of sensitive material.
