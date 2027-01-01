# Getting help

Start with the [English guide](README.md), [русское руководство](README.ru.md)
or `autoclean --help`. Reports in either language are welcome.

## Choose a channel

- **Unexpected deletion, unsafe paths or suspected privilege escalation**
  — Stop the job, pause its schedules and preserve relevant records locally.
  Follow [SECURITY.md](SECURITY.md) and
  [report the problem privately](https://github.com/andrchq/autoclean/security/advisories/new).
  Do not repeat the operation to collect evidence.
- **Incorrect output, installation problems or crashes** — Search
  [existing issues](https://github.com/andrchq/autoclean/issues), then open
  a [bug report](https://github.com/andrchq/autoclean/issues/new?template=bug_report.yml)
  if you have a new case.
- **A workflow you cannot complete** — Describe the goal and what should
  stay untouched in a
  [feature request](https://github.com/andrchq/autoclean/issues/new?template=feature_request.yml).

## Share the minimum needed

Include the autoclean version, Linux distribution and release, Bash version,
installation method, and whether the command ran as root, over SSH or on a
schedule. For a read-only reproduction, include only relevant output and the
exit status. An invented path such as `/example/cache` can stand in for a real
one. Preserve meaningful details like spaces and symbolic links.

Check even JSON and screenshots for hostnames, usernames, private paths, IP
addresses, registry names, credentials and application data. Leave out complete
logs, configurations and environment dumps. Test any operation that removes
files only with disposable data in an isolated environment.

Support is best effort. For a production incident, use your incident response
and backup procedures. autoclean cannot restore deleted files.
