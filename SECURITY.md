# Security policy

## Reporting a problem

If a command removes unexpected data, stop the job, pause its schedules and
preserve evidence privately. Avoid repeating a destructive operation. Use
your normal incident response and restore procedures.

Sign in to GitHub and [report the vulnerability privately](https://github.com/andrchq/autoclean/security/advisories/new).
You can also select **Report a vulnerability** on the repository's
[Security page](https://github.com/andrchq/autoclean/security). Keep details
out of public issues, comments and pull requests.

If you cannot access the form, open a public issue containing only “Private
security contact requested”. Wait for a verified private channel before
sharing any details.

Include the version or revision, distribution, kernel and filesystem type,
privilege level, expected and actual effects, and the smallest reproduction
with synthetic data. Report unexpected writes during preview, path or mount
boundary failures, unsafe permissions and misleading consent prompts as
security issues. Omit real credentials, keys, hostnames, raw journals,
customer data, full JSON reports and infrastructure identifiers.

The maintainer should reproduce the issue in isolation, agree on disclosure
with the reporter and include a regression test with the fix. There is no
guaranteed response time or commercial support.

## Versions

The [v2.0.0-rc.1 pre-release](https://github.com/andrchq/autoclean/releases/tag/v2.0.0-rc.1)
is the current review target. No stable 2.x security maintenance period
has been announced. The original 1.x startup and cleanup
risks are documented in the [audit](docs/AUDIT.md). Follow the
[migration guide](docs/operations.md#migrating-from-1x) before replacing 1.x.

## Trust boundaries

- Run privileged commands from a verified, administrator-controlled tree.
  Trust includes the launcher, all its modules, system utilities, package
  manager configuration, kernel and local service sockets. Avoid using
  `sudo` with a personal installation, a shared checkout or an unverified file.
- The installer accepts local files only. SHA256 detects changes relative
  to a trusted manifest. A party able to replace both the files and their
  hashes can defeat that check. The installer cannot establish authorship.
- A preview does not invoke cleanup. The process creates private scratch
  files and read-only clients can cause normal activity such as service
  logging. Protect saved output. File paths and package names can be sensitive.
- Apply requires root. It uses an installation lock and a separate lock under
  `/run/autoclean`. The latter also serializes system job changes. These locks
  coordinate autoclean processes. Other software need not honor them.
- [Linux mount identifiers](https://man7.org/linux/man-pages/man5/proc_pid_fdinfo.5.html),
  directory descriptors, strict ownership, inode checks and file leases reduce
  race risks. The last identity check and unlink are separate operations.
  A concurrent privileged writer, swapped mount namespace, faulty clock,
  compromised daemon or hostile filesystem is outside the threat model.
  Keep maintenance windows free of package transactions, log management and
  other administrative changes.
- The program never treats a large file, an orphan package or an unused
  volume as permission to delete it. Review retention requirements, backups
  and compliance obligations before giving consent. A lost session, failed
  command or power outage can leave a partial result. There is no rollback
  for cleanup.

See [the exact file policies](docs/operations.md#cleanup-boundaries) and
[local verification limits](docs/verification.md) before deploying.
