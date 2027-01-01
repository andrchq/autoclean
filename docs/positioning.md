# Where autoclean fits

A VPS reports “No space left on device.” The operator has one SSH session, a
service to keep running and no reason to trust a blanket cleanup command.
Start by checking both free space and free inodes. Then inspect a dry run to
see which actions are available and which data stays outside their scope.

## Choosing a tool

The links below describe each tool's documented capabilities.

| Operator's task | Useful starting point | What matters for autoclean |
| --- | --- | --- |
| Preview selected application cleaners from a shell | [BleachBit CLI](https://docs.bleachbit.org/doc/command-line-interface/) supports preview, exclusions and headless use. | Keep server defaults narrow. Leave personal application profiles alone. |
| Monitor a desktop and manage services or startup apps | [Stacer](https://oguzhaninan.github.io/Stacer-Web/) combines a graphical cleaner with those controls. | Keep remote maintenance usable over SSH and through a pipe. |
| Explore a directory tree interactively | [ncdu](https://dev.yorhel.nl/ncdu/man) offers a disk browser, deletion controls and JSON export. | Keep size rankings separate from cleanup eligibility. |
| Find the largest subtrees quickly | [dust](https://github.com/bootandy/dust#demo) visualizes relative sizes with depth and item limits. | A short ranked list should help an operator decide where to look next. |
| Apply a broad Linux cleanup profile | [Linux Cleaner CLI](https://github.com/hawaxgit/linux-cleaner-cli) documents previews and an aggressive Docker profile that includes unused volumes. | Exclude volumes even when the operator opts into container maintenance. |
| Enforce local temporary-file policy | [systemd-tmpfiles](https://www.freedesktop.org/software/systemd/man/latest/systemd-tmpfiles.html) applies [rules with several age checks](https://www.freedesktop.org/software/systemd/man/latest/tmpfiles.d.html). | A stale modification time alone cannot establish that a file is disposable. |

## Decisions an operator still has to make

- **Which resource ran out?** A filesystem can [run out of inodes while bytes
  remain available](https://docs.cloud.google.com/filestore/docs/capacity-issues).
  Check both counters on the affected filesystem before choosing a remedy.
- **Does an unused resource still hold valuable data?** [Docker volumes persist
  independently of their containers](https://docs.docker.com/engine/storage/volumes/).
  A detached volume may hold the state needed for the next deployment.
- **How much space could become available?** A [journal usage
  report](https://www.freedesktop.org/software/systemd/man/latest/journalctl.html)
  includes active files, while vacuuming affects archives. [Docker image
  sizes](https://docs.docker.com/reference/cli/docker/system/df/) can include
  shared layers. Adding those totals to a file estimate can overstate the gain.

## Questions to test with operators

These are hypotheses for the [next 90 days](../ROADMAP.md). Use disposable
fixtures and ask volunteers to describe their decisions without sharing host data.

| Scenario | Evidence to collect |
| --- | --- |
| A small VPS has spare bytes but no free inodes. | Can the operator identify the exhausted resource from a single report? |
| A self-hosted application stores its only copy of data in a detached volume. | Can the operator tell from the preview that the volume will survive? |
| A scheduled check lacks permission to inspect one resource. | Can a DevOps engineer distinguish an incomplete check from a successful empty result without reading terminal output? |
| The largest file is an active database. | Can a first-time user explain why it contributes nothing to the cleanup estimate? |

## Suggested GitHub metadata

**About**

> Inspect Linux disk and inode usage over SSH, preview cleanup and export JSON reports for headless servers.

**Topics**

`linux` `bash` `cli` `disk-usage` `disk-cleanup` `server-maintenance`
`sysadmin` `vps` `self-hosted` `devops` `systemd` `docker` `dry-run` `json`
