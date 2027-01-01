ARG DISTRO=debian:13-slim
FROM debian:13-slim AS bats
RUN apt-get update && apt-get install -y --no-install-recommends bats

FROM ${DISTRO}
# Install tools only during the image build. The test container has no network.
RUN if command -v apt-get >/dev/null; then \
      apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        bash coreutils diffutils findutils grep gzip make python3 tar util-linux; \
    elif command -v dnf >/dev/null; then \
      dnf -y --allowerasing install bash coreutils diffutils findutils grep gzip make python3 tar util-linux; \
    elif command -v pacman >/dev/null; then \
      pacman -Syu --noconfirm --needed bash coreutils diffutils findutils grep gzip make python tar util-linux; \
    else exit 1; fi
COPY --from=bats /usr/bin/bats /usr/bin/bats
COPY --from=bats /usr/lib/bats-core /usr/lib/bats-core
COPY --from=bats /usr/libexec/bats-core /usr/libexec/bats-core
WORKDIR /work
COPY . .
CMD ["/bin/bash", "tests/container.sh"]
