# Local verification record

## Scope

The 2.0.0-rc.1 work was checked on 2027-01-01 in disposable, offline QEMU
TCG guests on x86-64. The guests ran Linux `6.12.117+deb13-amd64` with
RAM-backed filesystems. No host paths, disks, service sockets or network
interfaces were passed through. Test clocks changed only inside disposable
guests to exercise retention without weakening production age checks.

Ubuntu used an Ubuntu 24.04.5 WSL root filesystem as a source of userspace
files. The other guests used distribution container filesystems and selected
distribution packages. These are targeted compatibility tests on a shared
kernel. They do not establish native boot, vendor kernel, storage driver,
SELinux or release-wide compatibility.

| Userland | Bash | Python | Backend | CLI, JSON preview, analysis, cache fixture |
| --- | --- | --- | --- | --- |
| Ubuntu 24.04.5 LTS | 5.2.21 | 3.12.3 | APT | Passed |
| Debian 13 | 5.2.37 | 3.13.5 | APT | Passed |
| AlmaLinux 9.9 | 5.1.8 | 3.9.25 | DNF | Passed |
| Rocky Linux 9.9 | 5.1.8 | 3.9.25 | DNF | Passed |
| Fedora 45 | 5.3.15 | 3.15.0 | DNF5 | Passed |
| Arch Linux rolling | 5.3.20 | 3.14.10 | pacman | Passed |

All six guests exercised an unprivileged preview. Cache tests placed real
package files in controlled directory layouts. They checked exclusions,
fresh and old files, a second application and preservation of unrelated
files. The Arch fixture used separate versioned filenames for copies of a
test package. It exercised the two-archive rule. DNF tests exercised both
`dnf` and `libdnf5` cache roots without contacting repositories.

## Safety and integration checks

- **Filesystem** — A same-device bind mount, hard links, symbolic links,
  symlinked ancestors, FIFOs, untrusted permissions, replacement after
  planning, active descriptors, read errors, missing locks, sparse files
  and duplicate selections were exercised in isolated test directories.
  A separately mounted 32 MiB tmpfs at `/var/log` exposed capacity counters.
  Its test file stayed out of root filesystem rankings.
  Debian also ran all 24 Python checks separately on ext4, XFS and Btrfs.
  Each filesystem was created on a temporary loop image in the guest's RAM.
  The fixtures included the bind-mount and open-file tests on each filesystem.
- **Journal** — Ubuntu with systemd `255.4-1ubuntu8.17` as PID 1, journald
  and D-Bus on a minimal target. A directory-wide age vacuum in a preliminary
  experiment removed an archive containing both old and recent entries.
  The candidate instead checked individual archives. With a one-day policy,
  only the fully old archive qualified. Its allocated size in one run was
  409,600 bytes. The preview matched the actual block count in each run.
  A missing confirmation, exclusion, symlink or held descriptor prevented
  removal. After closing the descriptor, one file was unlinked and another
  run removed zero. The mixed and recent archives survived. The active inode
  and control entries were preserved. `journalctl --verify` passed.
- **Scheduling** — On the same systemd target, the weekly example produced
  a preview under the unit restrictions. The terminal created, edited and
  deleted actual timer/service pairs. Daily, weekly and monthly schedules
  were verified. A calendar event returned busy during an open menu session,
  then completed after a retry. Editing and deleting a job canceled queued
  retries. A held lock reached the three-start limit. Exit 1 did not cause
  a retry. Runtime overrides for a unit prefix blocked activation, including
  overrides that only became visible on reload during an edit. Restored
  units stayed disabled in that case. Test times were local to the guest.
- **Container storage** — Debian 13 with rootful Docker 26.1.5, with and
  without Buildx 0.13.1, and rootful Podman 5.4.2 on VFS. Offline builds
  used `FROM scratch` and synthetic files. In each nonempty cache test,
  preview retained all 12 records. Approved cleanup removed four records
  aged ten days. Eight fresh records survived both cleanup and a repeat.
  A running and an exited container retained their identities, images and
  states. The running process kept its PID. SHA256 checks of control files
  on Docker and Podman volumes matched. Cache record sizes were never
  counted as measured disk savings.
- **Terminal** — A pseudo-terminal exercised arrows, Enter, return to menu,
  a 38-column Russian session and `NO_COLOR`. The [demo](demo.gif) came
  from an actual Ubuntu preview recorded with `tests/terminal.py --record`
  and rendered with [agg](https://github.com/asciinema/agg).
- **SSH and cron** — OpenSSH 9.6p1 connected to Dropbear 2025.89 on the
  guest's loopback interface with temporary keys. An unprivileged session
  returned one JSON preview without a terminal. A separate SSH PTY navigated
  the Russian menu and previewed the selected actions. The real Ubuntu
  cron daemon ran the unchanged system crontab example at Sunday 04:15.
  A local test mail sink received the preview. No mail left the guest.

## Repeat the automated checks

Use a fresh disposable guest and follow [CONTRIBUTING.md](../CONTRIBUTING.md).
The local tool set included Bats-core 1.11.1, ShellCheck 0.11.0, shfmt 3.13.1,
actionlint 1.7.12 and Gitleaks 8.30.1. Link and checksum checks are also
part of the installer tests. A second unprivileged run covers paths skipped
under root. The optional bind-mount test requires a disposable VM and its
own mount namespace.

The test tree contains 40 Bats cases, 24 Python checks and two terminal
sessions. One Bats case is intentionally unprivileged. The additional
25-case run as UID 65534 includes it. The bind-mount test runs in the VM,
outside the restricted container.

The hosted workflow matrix builds disposable containers for Ubuntu, Debian,
AlmaLinux, Rocky Linux, Fedora and Arch. It runs tests without host mounts
or service sockets. The real systemd, journal and container-engine scenarios
above were separate local VM experiments. They do not run in that workflow.
In a local VM, Docker also ran the container harness against a Debian 13
image imported offline with the specified tools. The root filesystem was
read-only, `/tmp` was an executable tmpfs, the network was disabled and
the process limit was 256. This exercised the runtime restrictions. It did
not exercise the online Dockerfile build or the hosted runners.

## Limits

See [GitHub Actions](https://github.com/andrchq/autoclean/actions) for
hosted results by revision. Pull requests also build the archive twice,
compare checksums, verify the installed license and run a JSON preview.
The local matrix does not cover every repository layout,
vendor kernel, filesystem, SSH client, rootless daemon, real downtime across
a host reboot, external logging backend or production workload. Bash 4.4
is the runtime minimum. The oldest Bash tested here was 5.1.8. Run a
read-only trial on the exact intended platform before considering an
automated cleanup policy.
