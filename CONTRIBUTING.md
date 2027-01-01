# Contributing to autoclean

Start with the [roadmap](ROADMAP.md) and [existing issues](https://github.com/andrchq/autoclean/issues).
Reports in English and Russian are welcome. Read the
[code of conduct](CODE_OF_CONDUCT.md). Report data loss, privilege problems
and other security defects through [SECURITY.md](SECURITY.md).

Submit only code and assets that you have the right to contribute under
the [MIT License](LICENSE). Identify the origin and license of any reused
material and retain all required notices. Do not commit private reports,
installer downloads, credentials or real server data.

## Reproduce a problem safely

Use a fresh disposable Linux VM or container with synthetic files. Never test
deletion against a normal workstation, server or host directory mounted into
a container. Leave the host Docker and Podman sockets disconnected. Use
dummy paths and remove private information from reports.

A useful report identifies the revision, distribution, kernel, Bash, Python,
filesystem, privilege level, invocation, observed exit code and expected
result. A minimal fixture is often more useful than an entire log.

## Development checks

A checkout needs the [runtime prerequisites](README.md#installation), GNU
Make, tar, gzip, Bats-core 1.5 or later, ShellCheck and shfmt. See
[the validation record](docs/verification.md) for the exact versions exercised.

```bash
make fmt
make lint
make test
make dist verify
```

Run tests inside the disposable environment. `make check` combines lint and
tests. The Docker harness also runs the CLI and installer suites without
privileges. From a reviewed checkout, build a local test image and run it
without a network or any host mounts.

```bash
docker build --build-arg DISTRO=debian:13-slim -f tests/Dockerfile -t autoclean-test .
docker run --rm --network none --read-only --tmpfs /tmp:exec,mode=1777 \
  --security-opt=no-new-privileges --pids-limit 256 autoclean-test
```

Only inside a disposable VM with its own mount namespace, root can run
`AUTOCLEAN_DISPOSABLE_VM=1 python3 -IB tests/test_filesystem.py -v` to include
the real bind-mount check. Never add a user-controlled cleanup root to the
production CLI for testing. The unit tests substitute a temporary tree in
the imported module.

## Where to make a change

| Concern | Files |
| --- | --- |
| Argument validation, consent, config | `autoclean`, `lib/cli.sh` |
| Dependencies, locks, diagnostics, signals | `lib/runtime.sh` |
| Planning, external tools and progress | `lib/actions.sh` |
| Directory descriptors, file policy, leases | `lib/fs.py` |
| Reports and JSON | `lib/report.sh`, `lib/report.py` |
| Terminal and calendar jobs | `lib/ui.sh`, `lib/schedule.sh` |
| Local installation and release allowlist | `install.sh`, `uninstall.sh`, `scripts/` |

Bash owns orchestration and the terminal. The Python standard library supplies
Linux descriptor calls, exact JSON encoding and metadata processing. Keep
the dependency set small. Document any change to the minimum version.

## Before opening a pull request

- Keep the change focused. Explain the problem and the evidence for the fix.
- Include a failing regression case and prove protected data is unchanged.
  Cover missing dependencies, interruption and repeat runs for new actions.
- Keep dry-run and apply on the same policy. Any new destructive action
  needs explicit consent, bounded paths, exclusions, a failure status and
  a clear explanation of what cannot be restored.
- Keep the manual, help, completion, English and Russian guides, JSON
  consumers and the release allowlist consistent. Update the changelog.
- List the checks that ran and any skips. Run `git diff --check` and verify
  the staged paths. Avoid broad permission changes and generated artifacts.
