# Operator guide

## Install a specific build

The [v2.0.0-rc.1 pre-release](https://github.com/andrchq/autoclean/releases/tag/v2.0.0-rc.1)
was published on 1 January 2027. As a regular user, download both files
into a new private directory and open that directory in your terminal.

- [autoclean-2.0.0-rc.1.tar.gz](https://github.com/andrchq/autoclean/releases/download/v2.0.0-rc.1/autoclean-2.0.0-rc.1.tar.gz)
- [SHA256SUMS](https://github.com/andrchq/autoclean/releases/download/v2.0.0-rc.1/SHA256SUMS)

GitHub's automatic **Source code** archives have different contents and
checksums. The published tag and release archive are unsigned. A checksum
from the same source can detect corruption but cannot authenticate the
publisher. **Before extracting anything**, compare the following output
with a digest obtained through an independent, trusted channel.

```bash
sha256sum autoclean-2.0.0-rc.1.tar.gz
```

Once the digest matches, check the downloaded manifest, unpack the archive
and check the second manifest inside it. If any step fails, investigate
before continuing.

```bash
sha256sum --strict --check SHA256SUMS &&
  tar -xzf autoclean-2.0.0-rc.1.tar.gz &&
  cd autoclean-2.0.0-rc.1 &&
  sha256sum --strict --check SHA256SUMS
```

From the verified directory, run `./autoclean --dry-run --safe` without
installing, or install a personal copy and check the result.

```bash
./install.sh --user --version 2.0.0-rc.1 &&
  export PATH="$HOME/.local/bin:$PATH" &&
  autoclean --version &&
  autoclean --dry-run --json
```

`--version` must match `VERSION` exactly, without a leading `v`. It selects no
network source. The installer checks the manifest again when present and
verifies the staged payload before publishing it. A Git checkout has no
release manifest. Review its provenance and changes separately.

### Paths and upgrades

| Installation | Command | Location |
| --- | --- | --- |
| Personal | `./install.sh --user` | `$HOME/.local` |
| System | `sudo ./install.sh --prefix /usr/local` | `/usr/local` |
| Custom | `./install.sh --prefix "$HOME/tools"` | `$HOME/tools` |
| Packaging stage | `./install.sh --prefix /usr --destdir "$PWD/stage"` | `$PWD/stage/usr` |

Use a trusted administrator-owned source tree for the system command. With a
checkout, `make install PREFIX=/usr/local` and `make uninstall PREFIX=/usr/local`
use the same installer and removal logic. `DESTDIR` is also accepted.

The payload lives in `lib/autoclean` under the prefix. It includes a verified
copy of the [MIT License](../LICENSE) at `lib/autoclean/LICENSE`.
Relative links expose
`bin/autoclean`, `bin/autoclean-uninstall`, `share/man/man1/autoclean.1` and
`share/bash-completion/completions/autoclean`. If your shell does not discover
the user prefix, run `source "$HOME/.local/share/bash-completion/completions/autoclean"`
in Bash and `man -M "$HOME/.local/share/man" autoclean`.

For an upgrade, pause jobs, let active runs finish, verify the next archive
and run its installer with the same prefix. Check `--version` and a fresh
preview before resuming automation. The installer refuses an occupied link,
a modified tree, a mounted payload or an unexpected file. Inspect conflicts
and save local edits outside the installation. Keep your previous verified
archive if you need to reinstall an earlier version. Reinstalling software
cannot restore data removed by cleanup.

## Migrating from 1.x

The legacy `cll` executable can update itself at startup. Inspect files and
units without invoking it. Start with these read-only commands.

```bash
command -v cll
systemctl list-timers --all 'autoclean*'
systemctl list-unit-files 'autoclean*'
systemctl cat autoclean@.service
```

1. Inspect the old task files in `/etc/autoclean/tasks`, cron entries and any
   custom paths used for the old installation. Back up policies separately.
2. For each confirmed old `autoclean-<id>.timer`, disable that exact unit with
   `systemctl disable --now`. Check the matching `autoclean@<id>.service` for
   pending or running work. Review a running job before intervening.
3. Recreate desired schedules as previews first. The new installer leaves
   `/usr/local/bin/cll`, 1.x task files and units in place. Retire only files
   positively identified as yours, then reload systemd. Avoid wildcard removal.
4. Switch scripts to `autoclean`. `cleanup-server.sh` in a complete checkout or
   archive forwards local arguments. A single copied script is insufficient.
   `--audit` still works. `--yes`, `--scheduled-task`, `--autoremove`,
   `--truncate-logs`, `--docker` and `--docker-volumes` are rejected.

## Cleanup boundaries

File plans use the root mount only. A separate `/var` or a bind mount inside a
candidate path can make an action incomplete. Inspect the mount and use a
native, site-specific policy where necessary. Never flatten permissions or
move private data just to satisfy the checks.

- **Package archives** — APT uses `/var/cache/apt/archives` and requires the
  existing archive lock for removal. DNF uses direct `packages` directories
  under recognized repository names in `/var/cache/dnf` and `/var/cache/libdnf5`.
  pacman uses `/var/cache/pacman/pkg`, keeps the two most recently modified
  archives per package and checks for `/var/lib/pacman/db.lck` before applying.
  Only recognized file names and formats qualify. Avoid concurrent package
  transactions. A local archive may be your last offline downgrade option.
- **Temporary files** — Only direct children of the opt-in directory
  `/var/tmp/autoclean-expired` qualify. The directory must be owned by root
  with mode 0700. Use it exclusively for data your own job has finished with.
  A valid name begins with an ASCII letter or digit, continues with letters,
  digits, underscores or hyphens and ends in `.tmp`. Access, modification and
  inode change times must all be older than the cutoff. The installer never
  creates or populates this directory. For service-specific lifecycles, review
  [tmpfiles.d](https://www.freedesktop.org/software/systemd/man/latest/tmpfiles.d.html).
- **Log rotations** — Only numbered `.gz`, `.xz` or `.zst` rotations of
  `syslog`, `kern.log`, `messages`, `dpkg.log` and `daemon.log` directly in
  `/var/log`. Review retention and incident-response requirements first.
- **Crash dumps** — Conventional compressed `core.*` systemd dump names only
  in `/var/lib/systemd/coredump`. Keep evidence for unresolved incidents.
- **Journal** — Only local persistent `system@…journal` archives under
  `/var/log/journal/<machine-id>`. Both modification and metadata change times
  must be old. Root checks the [archived state](https://systemd.io/JOURNAL_FILE_FORMAT/).
  [journalctl](https://www.freedesktop.org/software/systemd/man/latest/journalctl.html)
  supplies the last entry time and machine ID. The first and last timestamps
  must be ordered and older than the cutoff. A file lease must succeed before
  unlinking. This preserves a segment that starts early but ends recently.
  No forced rotation or directory-wide vacuum occurs. User journals, damaged
  `.journal~` files and the active journal stay in place. Accurate host time
  matters. Keep an independent archive for compliance.
- **Docker** — After explicit consent, the client uses `/run/docker.sock` and
  [builder prune](https://docs.docker.com/reference/cli/docker/builder/prune/)
  with `--filter until=168h --force`. This can make a future build slower.
  The daemon chooses eligible cache records at execution time. Preview
  checks availability and shows the policy. There is no per-layer promise.
  No container, image, system or volume prune is invoked. Podman inspection
  uses its existing local API socket and never starts the service itself.

All file actions skip links, multiply linked files, untrusted owners, unsafe
modes, mount transitions and unexpected names. Age includes both mtime and
ctime. A preview is an estimate. A file opened since the preview, a missing
package lock or lack of [Linux lease support](https://man7.org/linux/man-pages/man2/F_SETLEASE.2const.html)
can prevent execution. File identity is rechecked before unlinking. A failure
during one group can leave earlier deletions in place. Later groups are blocked.
Review the report and preview again before retrying.

## Configuration and exclusions

Use one literal `key=value` per line. Blank lines and lines beginning with
`#` are allowed. Use the keys in [the example](../examples/autoclean.conf).
No inline comments, quoting, commands, variable expansion or paths containing
`..` components. Duplicate scalar keys and unknown keys fail. A file must be
UTF-8, at most 64 KiB, regular, singly linked, owned by root or the caller
and protected from group and other writes. The path must have no symlinks
or untrusted parents. Root-owned sticky `/tmp` and `/var/tmp` may be ancestors.

Pass a system policy explicitly, for example
`/usr/local/bin/autoclean --dry-run --config /etc/autoclean.conf`.
Keep it root-owned with mode 0600. The CLI overrides scalar values. A color
opt-out from any source wins. Up to 128 literal absolute exclusions from
the file and CLI accumulate. They cover complete subtrees. There is no glob
expansion. Use the actual path shown in the preview. Symlink aliases do not
expand to their targets. An exclusion inside the machine's journal blocks the entire journal
action. Any exclusion disables Docker pruning because filesystem paths cannot
be reliably mapped to daemon objects. Service usage probes remain aggregate
queries. Exclusions do not filter the contents of those reports.

## Reading a report

For a scheduled check, capture stdout in a private location. Keep stderr and
the process status separate. This example creates a new, private report file.

```bash
umask 077
report=$(mktemp) || exit 3
rc=0
autoclean --analyze --json >"$report" || rc=$?
printf 'Report %s (exit %s)\n' "$report" "$rc"
python3 -m json.tool "$report"
```

Normal reports use `schema: 1`. Check `exit_code` and `status` before reading
the action list. An early error has `status: "error"` and a short `error` code.
The help and version modes have their own small JSON responses.

| Field | Meaning |
| --- | --- |
| `before`, `after` | Root filesystem space and inode counters, in bytes and counts. Unknown inode capacity is `null`. |
| `estimated_bytes` | Sum of candidate file blocks, counted once. Unknown service estimates contribute nothing. |
| `unknown_estimates` | Actions whose estimates are `null`. A zero file estimate can coexist with unknown Docker savings. |
| `unlinked_bytes` | Blocks attributed to files successfully unlinked. |
| `available_delta_bytes` | Signed change in space available on `/`. Concurrent activity and report files can affect it. |
| `actions[]` | Per-action status and policy. File actions include counts, a bounded preview, `preview_truncated` and skip reasons. Docker counts are `null`. |
| `analysis` | Read-only observations, separate local volume counters, inaccessible paths counted in `unreadable` and optional service probes. |

Directory groups such as `/var/lib` and `/usr/share` are non-overlapping
buckets on the root filesystem. Hard-linked data is counted once. The survey
skips home directories, credential directories, backup and selected database
and container trees. It does not open regular files for ranking. Large-file
ranking uses logical size. Package suggestions come from an APT simulation,
a local-only DNF query or `pacman -Qdtq`. Review them using your package
manager. Probe output may be truncated. No package is uninstalled.

| Exit | Interpretation |
| --- | --- |
| 0 | Completed. Check individual `empty`, `absent`, `excluded` or optional `unavailable` results. |
| 1 | Incomplete analysis, requested action unavailable or partial execution. Inspect what already changed. |
| 2 | Invalid input, conflicting modes, unsafe config or missing consent. |
| 3 | Missing dependency, insufficient privilege or unsafe runtime. |
| 4 | Another session holds a lock. Retry later. |
| 129, 130, 143 | Hangup, interrupt or termination. Check for partial changes. |

## Scheduling

Pick one scheduler. Start with a preview and decide who can read the report.
The examples assume a verified installation under `/usr/local`. Check for
existing units or cron entries before installing files. Do not overwrite
someone else's schedule.

### systemd

In an administrator-controlled source directory, inspect the service and timer.
After ensuring the destination filenames are unused, run the following.

```bash
sudo install -m 0644 examples/autoclean.service examples/autoclean.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now autoclean.timer
systemctl list-timers --all autoclean.timer
sudo journalctl -u autoclean.service --no-pager -n 10
```

The weekly example runs on Sunday at 04:15 local time with up to 15 minutes
of randomized delay. `Persistent=true` permits catch-up after downtime.
A busy result can trigger a retry after 60 seconds, subject to the unit's
start limit of three starts in five minutes. Check the program exit code
if systemd describes status 4 as `NOPERMISSION`.

The root menu in the default system install can manage multiple
`autoclean-job-<id>` timer/service pairs. Choose a daily time, weekly list
such as `Mon,Wed` or days of the month such as `1,15,31`. Missing calendar
dates are skipped. The menu displays the timezone and command before `SAVE`.
The three apply profiles use built-in defaults only. A custom retention policy
or exclusions require a separately reviewed unit with an explicit `--config`.
The menu checks the loaded fragment and drop-ins for both units. Editing an
inactive timer is refused. Changes stop both the timer and its service to
cancel queued retries. If a reload reveals an unexpected override, review
the restored pair with `systemctl cat` before manually enabling it.

### cron

The example uses the **system** crontab format, including the user field.
After checking the file and destination, install it with
`sudo install -m 0644 examples/autoclean.cron /etc/cron.d/autoclean`.
The preview runs each Sunday at 04:15. Check that cron mail is delivered
privately. The cron example has no automatic retries or downtime catch-up.

## Complete removal

1. Delete menu-managed jobs individually with **Scheduled jobs → Delete** and
   the confirmation word `DELETE`. Review modified units outside the menu.
2. If you installed the weekly example, run
   `sudo systemctl disable --now autoclean.timer` and
   `sudo systemctl stop autoclean.service`. Verify the unit files with
   `systemctl cat`. Remove only your copies of `/etc/systemd/system/autoclean.timer`
   and `/etc/systemd/system/autoclean.service`, then run `sudo systemctl daemon-reload`.
   For cron remove only the entry you installed in `/etc/cron.d/autoclean`.
3. Run `"$HOME/.local/bin/autoclean-uninstall"` for a personal install, or
   `sudo /usr/local/bin/autoclean-uninstall` for a system install. A verified
   source also supports `./uninstall.sh --prefix /absolute/prefix`. Check
   `type -a autoclean` for additional installations.
4. Review your own policy files, saved reports, old 1.x files and the private
   spool separately. The uninstaller preserves these and shared parent
   directories. Remove an unused spool with `rmdir` only when empty.
   The empty runtime lock directory under `/run` normally vanishes at reboot.
   Do not remove it while a process could still hold a lock.
