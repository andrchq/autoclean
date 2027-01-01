# The next 90 days

Day one starts when the maintainer invites testers to review the candidate.
The milestones below guide development. A date alone cannot qualify a release.

## Days 1–30 · Establish a baseline

- Check the private reporting channel in [SECURITY.md](SECURITY.md). Review
  attribution and required notices for any newly contributed material.
- Test the release archive in a clean environment. Record the exact distribution,
  Bash and tool versions, install method, test results and skipped checks.
- Ask VPS and self-hosting operators to try the read-only
  [scenarios](docs/positioning.md#questions-to-test-with-operators). Collect
  consented, redacted observations about confusing output or missing context.

**Deliverable** — A public compatibility table with evidence for each claim and
a short list of reproducible problems. An untested target stays marked untested.

## Days 31–60 · Test the boundaries

- Reproduce reported failures with synthetic data. Prioritize unexpected writes,
  missing exclusions, permission errors and misleading space estimates.
- Exercise the most requested configurations in disposable Linux VMs, including
  a separate mount and a running systemd instance. Test scheduling across a reboot.
- Walk through JSON reports with an automation user. Check that empty results,
  unavailable tools and partial operations are distinguishable.

**Deliverable** — Regression tests, updated examples in both languages and a log
of confirmed limitations. Keep discarded ideas and their reasons in the relevant
discussion.

## Days 61–90 · Decide whether to release

- Rebuild and verify archive checksums, test upgrades and removal, and rerun the
  matrix against the proposed release commit.
- Request a second review of the operations that can remove data. Document the
  outcomes and publish migration notes for legacy schedules.
- Share a short technical walkthrough in communities that welcome it. Include a
  failed or skipped operation and explain what the operator can safely do next.

**Release criteria** — No unresolved data-loss or privilege-boundary defects,
verified critical paths on every claimed platform, a verified archive with
its [license](LICENSE) and a working private reporting channel. Otherwise
keep the prerelease designation and document the remaining blockers.

## Contributor projects

These are proposed tasks. Check [existing issues](https://github.com/andrchq/autoclean/issues)
and [CONTRIBUTING.md](CONTRIBUTING.md) before starting.

| Suggested label | Task | Acceptance criteria |
| --- | --- | --- |
| `good first issue` | Explain an inode shortage in both READMEs. | Use synthetic figures, identify why free bytes remain and give a read-only next step in English and Russian. |
| `good first issue` | Check terminal wording on a narrow SSH session. | Capture the exact width and locale, reproduce any clipped warning in a pseudo-terminal test and retain a readable fallback. |
| `help wanted` | Verify a bind mount inside a candidate tree. | In a disposable VM, prove a sentinel survives both preview and execution, including a same-device mount. Record kernel and mount options. |
| `help wanted` | Compare container storage accounting across runtimes. | Use disposable Docker and rootless Podman instances with shared layers, an attached volume and a detached volume. Verify both volumes remain intact and explain the reported totals. |
| `help wanted` | Exercise timer recovery after downtime. | In a disposable VM, verify a missed run, overlapping invocation and schedule removal. Include unit logs with private identifiers removed. |

Track verified platforms, reproducible reports resolved and contributions
reviewed. Record download counts only with their source and time window.
Downloads cannot establish how many machines run autoclean.
