# autoclean

Inspect disk and inode pressure over SSH, preview candidate counts and paths,
and export one JSON report for your monitoring job.

[![Tests](https://github.com/andrchq/autoclean/actions/workflows/tests.yml/badge.svg)](https://github.com/andrchq/autoclean/actions/workflows/tests.yml)
[![Lint](https://github.com/andrchq/autoclean/actions/workflows/lint.yml/badge.svg)](https://github.com/andrchq/autoclean/actions/workflows/lint.yml)
[![Security](https://github.com/andrchq/autoclean/actions/workflows/security.yml/badge.svg)](https://github.com/andrchq/autoclean/actions/workflows/security.yml)
[![Last commit](https://img.shields.io/github/last-commit/andrchq/autoclean)](https://github.com/andrchq/autoclean/commits/)

[Русский](README.ru.md) · [Operations](docs/operations.md) · [Test evidence](docs/verification.md) · [Migration from 1.x](docs/operations.md#migrating-from-1x)

**[v2.0.0-rc.1](https://github.com/andrchq/autoclean/releases/tag/v2.0.0-rc.1)**
is available as a pre-release for testing. Start with a preview. Deletion
is irreversible. Review existing 1.x jobs before upgrading.

![Arrow keys select a preview of three package archives on Ubuntu](docs/demo.gif)

*Recorded in a disposable Ubuntu terminal with three test packages. Waiting
time was shortened. The session only previews changes.*

## Why autoclean?

A small VPS can reject new files while still showing gigabytes free. A large
log may still be open. A detached Docker volume may contain the only copy of
your database. Start by finding the constraint, then choose a maintenance
action with a narrow scope.

- See available space and inodes, ranked directories, large files and logs.
- Inspect potential package orphans, journal usage, Docker and Podman storage.
- Preview a file count, allocated blocks, sample paths and reasons for skips.
- Review changes interactively or request a specific operation in a script.
- Compare before and after counters and check the same outcome in JSON.

## Quick start

Download `autoclean-2.0.0-rc.1.tar.gz` and `SHA256SUMS` from the
[pre-release](https://github.com/andrchq/autoclean/releases/tag/v2.0.0-rc.1).
[Verify and unpack the archive](docs/operations.md#install-a-specific-build).
Run these commands as a regular user from the extracted directory or a
reviewed checkout.

```bash
./autoclean --version
./autoclean --analyze
./autoclean --dry-run --safe
./autoclean --interactive
```

With no arguments, `autoclean` opens a menu if both stdin and stdout are
terminals. Use **↑/↓** or **j/k**, **Enter** to select and **q** to go back.
In a pipeline or cron it defaults to a preview. `--safe` selects actions.
Only `--apply` or explicit approval in the menu can start cleanup.

## Installation

The runtime needs Linux with procfs, Bash 4.4+, Python 3.9+ (standard library),
GNU coreutils and util-linux. The installer also uses findutils, grep and
diffutils. Optional probes use distribution tools and local service clients.
See [tested environments](#tested-linux-environments).

```bash
./install.sh --user --version 2.0.0-rc.1 &&
  export PATH="$HOME/.local/bin:$PATH" &&
  autoclean --help &&
  autoclean --dry-run --json
```

The version argument checks the local source and never downloads anything.
A system install requires a trusted, administrator-controlled copy. From that
copy run `sudo ./install.sh --prefix /usr/local --version 2.0.0-rc.1`. Always
use the system installation for privileged work. Never pass a network response
to a privileged shell.

Run `man autoclean` for the manual. Bash completion is installed under the
same prefix. To update, verify the next archive and run its installer with
the same prefix. To uninstall, retire any schedules first, then run
`autoclean-uninstall` from that installation. See the [operator guide](docs/operations.md)
for checksum verification, custom prefixes, complete removal and legacy jobs.

## Examples

```bash
autoclean --analyze --min-large-size 1G --large-file-limit 20
autoclean --dry-run --cache --cache-age-days 60 --exclude /var/cache/dnf
autoclean --dry-run --journal --journal-max-age 60d
autoclean --dry-run --docker-builder
autoclean --interactive --lang ru
ssh my-vps /usr/local/bin/autoclean --analyze --json
```

For a reviewed system installation, preview as the same user who will apply
the policy. For example, `sudo /usr/local/bin/autoclean --dry-run --cache`.
If the scope is correct and you accept permanent removal, the corresponding
command is `sudo /usr/local/bin/autoclean --apply --cache`. Separate invocations
scan again. Use the menu to review and confirm the same file plan.

## Command reference

Choose one mode. Use a space between an option and its value.

| Option | Effect |
| --- | --- |
| `--help`, `-h` · `--version`, `-v` | Show usage or print the version. |
| `--analyze`, `--audit` | Add a read-only survey and service reports to the preview. |
| `--dry-run` | Preview the selected policy. Default for non-interactive use. |
| `--interactive` | Open the menu on a terminal. Incompatible with JSON or preset actions. |
| `--apply` | Require root and at least one named action. |
| `--safe` | Select `--cache` and `--tmp` together. Default preview selection. |
| `--cache` | Recognized package archives older than 30 days. |
| `--tmp` | Old disposable files in `/var/tmp/autoclean-expired` only. Default 14 days. |
| `--rotated-logs` | Compressed numbered rotations of selected system logs. Applying requires `--confirm-logs`. |
| `--crash-dumps` | Compressed systemd core files. Applying requires `--confirm-dumps`. |
| `--journal` | Old local system journal archives. Applying requires `--confirm-journal`. |
| `--docker-builder` | Local dangling build cache with `until=168h`. Applying requires `--confirm-docker`. |
| `--cache-age-days N`, `--tmp-age-days N` | Minimum age in days, 1–3650. |
| `--rotated-log-age-days N`, `--dump-age-days N` | Minimum age in days, 1–3650. Both default to 30. |
| `--journal-max-age Nd` | Retention from `1d` to `3650d`. Default `30d`. |
| `--min-large-size SIZE`, `--active-log-min-size SIZE` | Report thresholds, default `500M` and `100M`. Binary units `K`, `M`, `G` or `T`. |
| `--large-file-limit N` | Show 1–100 paths per list, default 10. **Does not cap removal.** |
| `--config FILE` | Read a settings file explicitly. |
| `--exclude PATH` | Skip an absolute path and its descendants. Repeatable. |
| `--lang en`, `--lang ru` | English by default, Russian on request. |
| `--no-color` | Disable colors. The `NO_COLOR` environment variable also works. |
| `--json` | Write one JSON document to stdout. Diagnostics go to stderr. |

[Report fields, exit codes and examples](docs/operations.md#reading-a-report)
cover incomplete runs, automation and unknown estimates.

## Tested Linux environments

These are the x86-64 userlands exercised in disposable VMs on a common Linux
kernel. The table describes the scope of testing. It does not certify every
kernel, storage layout or service combination.

| Distribution | Package backend | Locally exercised |
| --- | --- | --- |
| Ubuntu 24.04.5 LTS | APT | CLI, analysis, cache, systemd, journald, SSH and cron |
| Debian 13 | APT | CLI, analysis, cache, Docker, Podman, ext4, XFS and Btrfs fixtures |
| AlmaLinux 9.9 | DNF | CLI, analysis and cache fixtures |
| Rocky Linux 9.9 | DNF | CLI, analysis and cache fixtures |
| Fedora 45 | DNF5 | CLI, analysis and cache fixtures |
| Arch Linux rolling | pacman | CLI, analysis and cache retention fixtures |

See [verification notes](docs/verification.md) for tool versions, storage tests,
unverified cases and CI scope.

## Safety model

- The survey ranks files on the root filesystem under `/var`, `/usr` and `/opt`.
  It skips private trees and mounted subtrees. Common separate local mounts
  get capacity counters only. Shared temporary directories get a shallow count.
- A large file, an orphan package or an inactive container is a finding.
  autoclean never uses that finding to remove packages, kernels, images,
  containers or volumes. It never truncates an active log.
- File cleanup uses fixed roots and name rules. Directory descriptors, ownership,
  permissions, mount IDs, hard-link counts, identity checks and Linux file
  leases constrain deletion. Skips are reported. Root performs extra format checks.
- Journal cleanup checks archive state and the last record. Docker uses the
  local Unix socket only. Its potential savings are unknown and stay out of the
  estimate. Podman support is read-only.
- No self-update, automatic privilege escalation or background installation.
  A partial operation can leave files removed. **There is no undo.**

Read [the exact boundaries](docs/operations.md#cleanup-boundaries) before
enabling changes. See [SECURITY.md](SECURITY.md) for the threat model.
[Report suspected vulnerabilities or unexpected data loss privately](https://github.com/andrchq/autoclean/security/advisories/new).

## Configuration

Start with [examples/autoclean.conf](examples/autoclean.conf) or this short policy.

```ini
lang=en
cache_age_days=60
exclude=/var/cache/apt/archives
```

Pass the file with `autoclean --config ./autoclean.conf --dry-run`.
Settings are literal UTF-8 data. There is no shell expansion or implicit
configuration lookup. CLI values take precedence and exclusions accumulate.
Configuration cannot enable cleanup or grant consent.

## Automation

The supplied [systemd timer](examples/autoclean.timer) and
[cron entry](examples/autoclean.cron) run a weekly **preview**. Installation
activates neither. The menu can manage separate daily, weekly and monthly
systemd timers on a system installation. [Scheduling instructions](docs/operations.md#scheduling)
cover missed runs, permissions and removal.

## FAQ

**Why is my estimate smaller than the disk usage report?** Only eligible
file blocks count. Sparse files can occupy fewer blocks than their logical
size. Other processes, snapshots and shared storage can affect the real delta.

**Why did `--tmp` find nothing?** The private spool is opt-in. Files in shared
`/tmp` and `/var/tmp` may belong to a running service. Age alone is insufficient.

**Can I run it without root?** Yes, for analysis and previews. Unreadable
paths can make a report incomplete. A privileged preview can reject candidates
that passed unprivileged metadata checks.

## Troubleshooting

| Symptom | Next step |
| --- | --- |
| Exit 1 or `partial` | Inspect `actions`, `skipped`, `analysis.unreadable` and probe statuses. Recheck with a preview. |
| Exit 2 | Check mode conflicts, confirmation flags, config syntax and permissions. |
| Exit 3 | Verify dependencies, Linux procfs and a root-owned sticky `/tmp` with mode 1777. |
| Exit 4 | Close the other session or wait for it to finish. Leave locks intact. |
| Menu unavailable over SSH | Request a terminal with `ssh -t my-vps /usr/local/bin/autoclean --interactive`. |
| Plenty of bytes, no new files | Check free inodes and use `df -i /var` to identify the affected mount. |

## Roadmap and contributions

The [90-day roadmap](ROADMAP.md) prioritizes reproducible operator reports,
storage safety and release readiness. See [contribution guidelines](CONTRIBUTING.md),
[community standards](CODE_OF_CONDUCT.md), [support](SUPPORT.md) and
[the original audit](docs/AUDIT.md). The [comparison with other tools](docs/positioning.md)
explains the focus on headless systems.

## License

autoclean is distributed under the [MIT License](LICENSE).
Keep the copyright and permission notices with copies or substantial portions
of the software. The installer places the license in `lib/autoclean/LICENSE`
under the selected prefix.
