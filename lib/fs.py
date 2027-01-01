"""Linux descriptor operations for autoclean. All deletion roots are constants."""

import errno
import fcntl
import json
import os
import re
import signal
import stat
import subprocess
import sys
import time
from collections import Counter, defaultdict
from contextlib import contextmanager

ROOT = "/"
SPOOL = "/var/tmp/autoclean-expired"
ARCHIVES = "/var/cache/apt/archives"
JOURNAL = "/var/log/journal"
DIRECTORIES = {
    "apt": (ARCHIVES,),
    "dnf": ("/var/cache/dnf", "/var/cache/libdnf5"),
    "pacman": ("/var/cache/pacman/pkg",),
    "tmp": (SPOOL,),
    "logs": ("/var/log",),
    "dumps": ("/var/lib/systemd/coredump",),
    "journal": (JOURNAL,),
}
NAMES = {
    "apt": r"[a-z0-9][a-z0-9+.-]*_[a-zA-Z0-9+.%~:-]+_[a-z0-9-]+\.deb",
    "dnf": r"[a-zA-Z0-9_+.-]+-[0-9][a-zA-Z0-9.+_~^-]*-[a-zA-Z0-9.+_~^-]+\.[a-z0-9_]+\.rpm",
    "pacman": r"([a-zA-Z0-9@+_.-]+)-[^/\s-]+-[0-9.]+-[a-z0-9_]+\.pkg\.tar\.(?:xz|zst)",
    "tmp": r"[a-zA-Z0-9][a-zA-Z0-9_-]*\.tmp",
    "logs": r"(?:syslog|kern\.log|messages|dpkg\.log|daemon\.log)\.[1-9][0-9]*\.(?:gz|xz|zst)",
    "dumps": r"core\.[\w.-]+\.[0-9]+\.[a-f0-9]{32}\.[0-9]+\.[0-9]+\.(?:zst|lz4|xz)",
    "journal": r"system@[0-9a-f]{32}-[0-9a-f]{16}-[0-9a-f]{16}\.journal",
}
MAGIC = {
    "deb": b"!<arch>\ndebian-binary", "rpm": b"\xed\xab\xee\xdb",
    "xz": b"\xfd7zXZ\x00", "zst": b"\x28\xb5\x2f\xfd",
    "gz": b"\x1f\x8b", "lz4": b"\x04\x22\x4d\x18",
}
DIR = os.O_DIRECTORY | os.O_NOFOLLOW
FILE = os.O_NOFOLLOW | os.O_NONBLOCK


def excluded(path, exclusions):
    return any(x == "/" or path == x or path.startswith(x + "/") for x in exclusions)


def require(ok):
    if not ok:
        raise OSError(errno.EPERM, "safety check failed")


def mount_id(fd):
    with open(f"/proc/self/fdinfo/{fd}", encoding="ascii") as info:
        for line in info:
            if line.startswith("mnt_id:"):
                return int(line.split()[1])
    raise OSError(errno.ENOTSUP, "no mount ID")


@contextmanager
def directory(path, config=False):
    """Pin each component. A same-device bind also changes mnt_id."""
    fd = os.open(ROOT, DIR)
    try:
        root_mount = mount_id(fd)
        current = ""
        for part in path.split("/")[1:]:
            if not part:
                continue
            require(part not in (".", ".."))
            current += "/" + part
            child = os.open(part, DIR | (os.O_PATH if config else 0), dir_fd=fd)
            os.close(fd)
            fd = child
            st = os.fstat(fd)
            sticky = current in ("/tmp", "/var/tmp") and st.st_uid == 0 and st.st_mode & stat.S_ISVTX
            require(st.st_uid in (0, os.geteuid() if config else 0))
            require(sticky or not st.st_mode & 0o022)
            if config:
                continue
            require(mount_id(fd) == root_mount)
            if current == SPOOL:
                require(stat.S_IMODE(st.st_mode) == 0o700)
        yield fd
    finally:
        os.close(fd)


def read_config(path):
    require(".." not in path.split("/") and not path.endswith("/"))
    parent, name = os.path.split(os.path.abspath(path))
    with directory(parent, config=True) as fd:
        with os.fdopen(os.open(name, FILE, dir_fd=fd), "rb") as stream:
            st = os.fstat(stream.fileno())
            require(stat.S_ISREG(st.st_mode) and st.st_uid in (0, os.geteuid()))
            require(st.st_nlink == 1 and not st.st_mode & 0o022 and st.st_size <= 65536)
            data = stream.read(65537)
            require(len(data) <= 65536 and b"\x00" not in data)
            sys.stdout.write(data.decode("utf-8").replace("\r\n", "\n"))


def regular(st):
    return (stat.S_ISREG(st.st_mode) and st.st_uid == 0 and st.st_nlink == 1
            and not st.st_mode & 0o6022)


def identity(st):
    return [st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns]


def eligible(fd, kind, cutoff, skipped, path, exclusions):
    """Only direct children of an allowlisted leaf. Pin versions for pacman."""
    by_package = defaultdict(list)
    for name in sorted(os.listdir(fd)):
        match = re.fullmatch(NAMES[kind], name, re.ASCII)
        if not match:
            continue
        if excluded(path + "/" + name, exclusions):
            skipped["excluded"] += 1
            continue
        try:
            st = os.stat(name, dir_fd=fd, follow_symlinks=False)
        except OSError:
            skipped["inaccessible"] += 1
            continue
        if not regular(st):
            skipped["protected"] += 1
            continue
        if kind == "pacman":
            by_package[match[1]].append((st.st_mtime_ns, name, st))
        elif max(st.st_mtime, st.st_ctime) < cutoff:
            if kind == "tmp" and st.st_atime >= cutoff:
                continue
            yield name, st
    for versions in by_package.values():
        retained = 0
        for _, name, st in sorted(versions, reverse=True):
            if retained < 2:
                # An invalid, mounted or excluded entry cannot displace a
                # recognizable archive from the protected pair.
                try:
                    check_file(fd, name, st, False, path, cutoff)
                except OSError:
                    skipped["busy_or_unverified"] += 1
                    continue
                retained += 1
            elif max(st.st_mtime, st.st_ctime) < cutoff:
                yield name, st


@contextmanager
def archive_lock(fd, needed):
    if not needed:
        yield
        return
    lock = os.open("lock", os.O_RDWR | FILE, dir_fd=fd)
    try:
        require(regular(os.fstat(lock)) and mount_id(lock) == mount_id(fd))
        fcntl.lockf(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield
    finally:
        os.close(lock)


def journal_tail(fd, name, machine, cutoff):
    """Ask the native reader for the last timestamp, never for a log message."""
    try:
        result = subprocess.run(
            ["/usr/bin/journalctl", "--no-pager", "--quiet", "--lines=1", "--output=json",
             "--output-fields=__REALTIME_TIMESTAMP,_MACHINE_ID", f"--file=/proc/self/fd/{fd}/{name}"],
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            pass_fds=(fd,), env={"LC_ALL": "C", "PATH": "/usr/bin:/bin"}, timeout=10, check=True)
        entry = json.loads(result.stdout)
        first = int(name.rsplit("-", 1)[1][:-8], 16)
        last = int(entry["__REALTIME_TIMESTAMP"])
        require(entry["_MACHINE_ID"] == machine and 0 < first <= last < cutoff * 1_000_000)
    except (subprocess.SubprocessError, KeyError, TypeError, ValueError) as error:
        raise OSError(errno.EIO, "cannot verify archived journal") from error


def check_file(fd, name, st, remove, path, cutoff):
    # A non-root preview can verify metadata even without content access.
    flags = FILE | (os.O_NOATIME if os.geteuid() == 0 else os.O_PATH)
    file_fd = os.open(name, flags, dir_fd=fd)
    try:
        require(identity(os.fstat(file_fd)) == identity(st))
        require(mount_id(fd) == mount_id(file_fd))
        magic = MAGIC.get(name.rsplit(".", 1)[-1])
        if magic and os.geteuid() == 0:
            require(os.read(file_fd, len(magic)) == magic)
        if name.endswith(".journal"):
            if os.geteuid() == 0:
                # The fixed prefix from systemd.io/JOURNAL_FILE_FORMAT/ marks
                # ARCHIVED as 2. Reject online, offline and unknown states.
                header = os.pread(file_fd, 17, 0)
                require(header[:8] == b"LPKSHHRH" and header[16:] == b"\x02")
            journal_tail(fd, name, path.rsplit("/", 1)[-1], cutoff)
        if remove:
            # F_WRLCK refuses an open file. Unsupported filesystems fail closed.
            fcntl.fcntl(file_fd, fcntl.F_SETLEASE, fcntl.F_WRLCK)
            now = os.stat(name, dir_fd=fd, follow_symlinks=False)
            require(regular(now) and identity(now) == identity(st))
            if path == SPOOL:
                require(now.st_atime < cutoff)
            require(fcntl.fcntl(file_fd, fcntl.F_GETLEASE) == fcntl.F_WRLCK)
            os.unlink(name, dir_fd=fd)
    finally:
        os.close(file_fd)


def leaves(kind, base, exclusions):
    if kind != "dnf":
        yield base
        return
    with directory(base) as fd:
        for repo in sorted(os.listdir(fd)):
            if re.fullmatch(r"[a-zA-Z0-9._:-]+-[0-9a-f]{8,64}", repo):
                leaf = f"{base}/{repo}/packages"
                if not excluded(leaf, exclusions):
                    yield leaf


def scan(action, kind, days, exclusions, seen, original=None):
    """Re-discover from policy on apply. A manifest can only narrow the set."""
    skipped = Counter()
    items = {}
    cutoff = time.time() - days * 86400
    locations = DIRECTORIES.get(kind, ())
    state = "absent" if locations else "unsupported"
    errors = 0
    if kind == "journal":
        try:
            path = journal_path(exclusions)
            if not path:
                state = "excluded"
                locations = ()
            elif not os.access("/usr/bin/journalctl", os.X_OK):
                state = "unsupported"
                locations = ()
            else:
                locations = (path,)
        except FileNotFoundError:
            locations = ()
        except OSError:
            locations = ()
            errors += 1
            skipped["unsafe_or_inaccessible"] += 1
    if kind == "pacman" and original and os.path.lexists(os.path.join(ROOT, "var/lib/pacman/db.lck")):
        return dict(action=action, days=days, status="partial", skipped={"locked": len(original)},
                    files={}, bytes=0, errors=len(original))
    for base in locations:
        if excluded(base, exclusions):
            state = "excluded"
            continue
        try:
            for path in leaves(kind, base, exclusions):
                try:
                    with directory(path) as fd, archive_lock(fd, kind == "apt" and original is not None and bool(original)):
                        state = "empty"
                        for name, st in eligible(fd, kind, cutoff, skipped, path, exclusions):
                            full = path + "/" + name
                            key = st.st_dev, st.st_ino
                            if key in seen:
                                skipped["excluded"] += 1
                                continue
                            item = {"id": identity(st), "bytes": st.st_blocks * 512}
                            if original is not None and original.get(full) != item:
                                continue
                            try:
                                check_file(fd, name, st, original is not None, path, cutoff)
                            except OSError as exc:
                                if exc.errno not in (errno.EPERM, errno.EAGAIN, errno.ELOOP):
                                    errors += 1
                                skipped["busy_or_unverified"] += 1
                                continue
                            seen.add(key)
                            items[full] = item
                except FileNotFoundError:
                    continue
        except FileNotFoundError:
            continue
        except OSError as exc:
            errors += 1
            skipped["locked" if exc.errno == errno.EAGAIN else "unsafe_or_inaccessible"] += 1
    if items:
        state = "planned" if original is None else "done"
    if original is not None:
        errors += len(original.keys() - items.keys())
    if errors or skipped["inaccessible"]:
        state = "partial"
    return dict(action=action, days=days, status=state, skipped=skipped, files=items,
                bytes=sum(x["bytes"] for x in items.values()), errors=errors)


def plan(args, apply):
    selection, manager, *values = args
    require(manager in ("apt", "dnf", "pacman", "unknown"))
    ages = dict(zip(("cache", "tmp", "logs", "dumps", "journal"), map(int, values[:5])))
    require(len(ages) == 5 and all(1 <= d <= 3650 for d in ages.values()))
    previous = {}
    if apply:
        require(os.geteuid() == 0)
        signal.signal(signal.SIGIO, signal.SIG_IGN)
        previous = json.load(sys.stdin)
    groups = {}
    seen = set()
    for action in ages:
        if action in selection.split(","):
            kind = manager if action == "cache" else action
            old = previous[action]["files"] if apply else None
            groups[action] = scan(action, kind, ages[action], values[5:], seen, old)
            if apply and groups[action]["status"] in ("partial", "unsupported"):
                # The report marks any remaining planned steps as blocked.
                break
    json.dump(groups, sys.stdout)
    return int(any(g["status"] in ("partial", "unsupported") for g in groups.values()))


def journal_path(exclusions):
    # Restrict the plan to the local machine's persistent log directory.
    with directory("/etc") as etc, os.fdopen(os.open("machine-id", FILE, dir_fd=etc), "rb") as source:
        require(regular(os.fstat(source.fileno())))
        raw = source.read(64).strip()
    require(re.fullmatch(b"[0-9a-f]{32}", raw))
    machine = raw.decode("ascii")
    path = JOURNAL + "/" + machine
    if excluded(path, exclusions) or any(x.startswith(path + "/") for x in exclusions):
        return None
    with directory(path) as fd:
        for name in os.listdir(fd):
            child = os.open(name, os.O_PATH | os.O_NOFOLLOW, dir_fd=fd)
            try:
                require(regular(os.fstat(child)) and mount_id(child) == mount_id(fd))
                require(name.endswith((".journal", ".journal~")))
            finally:
                os.close(child)
    return path


if __name__ == "__main__":
    try:
        command, *params = sys.argv[1:]
        if command == "config":
            read_config(*params)
        elif command in ("plan", "apply"):
            sys.exit(plan(params, command == "apply"))
        else:
            sys.exit(3)
    except (OSError, ValueError, TypeError, KeyError):
        sys.exit(3)
