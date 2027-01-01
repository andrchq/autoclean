"""Metadata-only surveys and serialization. Never used to choose deletion targets."""

import heapq
import json
import os
import re
import stat
import sys
import time
from collections import Counter
from pathlib import Path


def snapshot(path="/", fd=None):
    s = os.statvfs("/") if fd is None else os.fstatvfs(fd)
    return dict(path=path, total_bytes=s.f_blocks * s.f_frsize,
                used_bytes=(s.f_blocks - s.f_bfree) * s.f_frsize,
                available_bytes=s.f_bavail * s.f_frsize,
                total_inodes=s.f_files or None, free_inodes=s.f_favail if s.f_files else None)


def threshold(value):
    return int(value[:-1]) * 1024 ** ("KMGT".index(value[-1].upper()) + 1)


def mounted():
    with open("/proc/self/mountinfo", encoding="utf-8", errors="surrogateescape") as lines:
        return {re.sub(r"\\([0-7]{3})", lambda m: chr(int(m[1], 8)), line.split(" ", 5)[4]):
                line.split(" - ", 1)[1].split(" ", 1)[0]
                for line in lines}


def volume_stats(mounts, excludes):
    """Report separate local filesystems without enumerating their contents."""
    local = {"ext2", "ext3", "ext4", "xfs", "btrfs", "f2fs", "zfs", "tmpfs", "overlay"}
    for path in ("/var", "/var/cache", "/var/log", "/var/lib", "/var/tmp", "/tmp", "/usr", "/opt"):
        if mounts.get(path) not in local or any(
                x == "/" or path == x or path.startswith(x + "/") for x in excludes):
            continue
        if path.startswith("/var/") and "/var" in mounts and mounts["/var"] not in local:
            continue
        try:
            fd = os.open("/", os.O_PATH | os.O_DIRECTORY)
            try:
                for part in path.split("/")[1:]:
                    child = os.open(part, os.O_PATH | os.O_NOFOLLOW | os.O_DIRECTORY, dir_fd=fd)
                    os.close(fd)
                    fd = child
                yield snapshot(path, fd)
            finally:
                os.close(fd)
        except OSError:
            yield dict(path=path, error="inaccessible")


def survey(size, active, days, limit, *excludes):
    minimum, log_min, n = threshold(size), threshold(active), int(limit)
    cutoff = time.time() - int(days) * 86400
    top = []
    directories = Counter()
    seen = set()
    logs = []
    hidden = 0
    stale = 0
    device = os.stat("/").st_dev
    mounts = mounted()
    private = ("/var/backups", "/var/spool", "/var/mail", "/var/lib/docker",
               "/var/lib/containers", "/var/lib/kubelet", "/var/lib/private",
               "/var/lib/mysql", "/var/lib/postgresql", "/var/lib/mongodb")

    boundaries = private + excludes

    def skip(path):
        return path in mounts or any(path == x or path.startswith(x + "/") or x == "/"
                                     for x in boundaries)

    def visit(path, fd, depth):
        nonlocal hidden, stale
        if depth > 64:
            hidden += 1
            return
        with os.scandir(fd) as entries:
            for entry in entries:
                name = entry.name
                full = path + "/" + name
                if skip(full) or name in (".ssh", ".gnupg"):
                    continue
                try:
                    st = entry.stat(follow_symlinks=False)
                    if st.st_dev != device:
                        continue
                    if stat.S_ISDIR(st.st_mode):
                        if path in ("/tmp", "/var/tmp"):
                            continue
                        child = os.open(name, os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd)
                        try:
                            opened = os.fstat(child)
                            if opened.st_dev != device or opened.st_ino != st.st_ino:
                                hidden += 1
                                continue
                            visit(full, child, depth + 1)
                        finally:
                            os.close(child)
                        continue
                    if not stat.S_ISREG(st.st_mode):
                        continue
                    if path in ("/tmp", "/var/tmp"):
                        stale += int(max(st.st_atime, st.st_mtime, st.st_ctime) < cutoff)
                        continue
                    if st.st_nlink > 1:
                        if st.st_ino in seen:
                            continue
                        seen.add(st.st_ino)
                    # Buckets do not overlap. Include files at the root of each tree.
                    bucket = "/".join(path.split("/")[:3])
                    directories[bucket] += st.st_blocks * 512
                    if st.st_size >= minimum:
                        heapq.heappush(top, (st.st_size, full))
                        if len(top) > n:
                            heapq.heappop(top)
                    if (path == "/var/log" and name in ("syslog", "kern.log", "syslog.1", "kern.log.1")
                            and st.st_size >= log_min):
                        logs.append((st.st_size, full))
                except OSError:
                    hidden += 1

    for root in ("/var", "/usr", "/opt", "/tmp"):
        if skip(root):
            continue
        try:
            fd = os.open(root, os.O_DIRECTORY | os.O_NOFOLLOW)
            try:
                visit(root, fd, 0)
            finally:
                os.close(fd)
        except FileNotFoundError:
            pass
        except OSError:
            hidden += 1
    volumes = list(volume_stats(mounts, excludes))
    hidden += sum("error" in v for v in volumes)
    return dict(volumes=volumes,
                directories=[dict(path=k, allocated_bytes=v) for k, v in directories.most_common(n)],
                large_files=[dict(path=p, size_bytes=b) for b, p in sorted(top, reverse=True)],
                large_logs=[dict(path=p, size_bytes=b) for b, p in sorted(logs, reverse=True)],
                stale_temp_files=stale, unreadable=hidden)


def collect(work, version, mode, distro, manager, code, limit):
    home = Path(work)

    def read(name):
        return json.loads((home / name).read_bytes())

    before, after = read("before"), read("after")
    results = read("result") if mode == "apply" else {}
    actions = []
    for name, group in read("plan").items():
        outcome = results.get(name)
        files = group["files"]
        removed = outcome["files"] if outcome else {}
        state = (outcome or group)["status"]
        if mode == "apply" and not outcome and state == "planned":
            state = "blocked"
        if group["status"] == "partial":
            state = "partial"
        actions.append(dict(action=name, status=state, age_days=group["days"],
                            estimated_bytes=group["bytes"], candidates=len(files),
                            removed=len(removed), unlinked_bytes=outcome["bytes"] if outcome else 0,
                            skipped=(outcome or group)["skipped"],
                            failed=len(files) - len(removed) if outcome else 0,
                            preview_truncated=len(files) > int(limit),
                            preview=[dict(path=p, bytes=d["bytes"]) for p, d in
                                     sorted(files.items(), key=lambda t: -t[1]["bytes"])[:int(limit)]]))
    for line in (home / "external").read_text().splitlines():
        name, state, policy = line.split("\t")
        actions.append(dict(action=name, status=state, policy=policy, estimated_bytes=None,
                            candidates=None, removed=None, unlinked_bytes=None))
    data = dict(schema=1, version=version, mode=mode, distribution=distro, package_manager=manager,
                privileged=os.geteuid() == 0, status="partial" if int(code) else "ok",
                exit_code=int(code), before=before, after=after,
                available_delta_bytes=after["available_bytes"] - before["available_bytes"],
                estimated_bytes=sum(a["estimated_bytes"] or 0 for a in actions),
                unlinked_bytes=sum(a["unlinked_bytes"] or 0 for a in actions),
                unknown_estimates=sum(a["estimated_bytes"] is None for a in actions),
                actions=actions)
    if mode == "analyze":
        data["analysis"] = read("survey")
        probes = {}
        for line in (home / "probes").read_text().splitlines():
            name, state = line.split()
            rows = []
            if state == "ok":
                with (home / name).open(encoding="utf-8", errors="replace") as stream:
                    for raw in stream:
                        if name == "packages" and manager == "apt":
                            if not raw.startswith("Remv "):
                                continue
                            raw = raw.split()[1]
                        rows.append(raw.strip()[:300])
                        if len(rows) > int(limit):
                            break
            probes[name] = dict(status=state, lines=rows[:int(limit)], truncated=len(rows) > int(limit))
        data["analysis"]["probes"] = probes
    return data


def printable(value):
    if value is None:
        return "?"
    return "".join(c if c.isprintable() else ascii(c)[1:-1] for c in str(value)) or "-"


def rows(data):
    # A tab stream with escaped fields for Bash. Keep JSON independent of locale.
    def emit(*values):
        print("\t".join(map(printable, values)))

    for a in data["actions"]:
        emit("action", a["action"], a["status"], a["candidates"], a["estimated_bytes"],
             a["removed"], a.get("age_days", a.get("policy")))
        for key, count in a.get("skipped", {}).items():
            emit("skip", key, count)
        if data["mode"] != "apply":
            for item in a.get("preview", []):
                emit("file", item["bytes"], item["path"])
            if a.get("preview_truncated"):
                emit("truncated", len(a["preview"]), a["candidates"])
    emit("estimate", data["estimated_bytes"], data["unknown_estimates"])
    for key in ("before", "after"):
        s = data[key]
        emit(key, s["available_bytes"], s["used_bytes"], s["free_inodes"], s["total_inodes"])
    if data["mode"] == "apply":
        emit("delta", data["available_delta_bytes"], data["unlinked_bytes"])
    if "analysis" in data:
        info = data["analysis"]
        for volume in info["volumes"]:
            emit("volume", volume["path"], volume.get("available_bytes"),
                 volume.get("free_inodes"), volume.get("total_inodes"))
        for key in ("directories", "large_files", "large_logs"):
            emit("section", key)
            for item in info[key]:
                emit("file", item.get("size_bytes", item.get("allocated_bytes")), item["path"])
        emit("stale", info["stale_temp_files"], info["unreadable"])
        for name, probe in info["probes"].items():
            emit("probe", name, probe["status"])
            for line in probe["lines"]:
                emit("line", line)
            if probe["truncated"]:
                emit("line", "…")


if __name__ == "__main__":
    command, *args = sys.argv[1:]
    if command == "rows":
        rows(json.load(sys.stdin))
    else:
        report = {"snapshot": snapshot, "survey": survey, "collect": collect}[command](*args)
        print(json.dumps(report, ensure_ascii=True, separators=(",", ":")))
        if command == "survey" and report["unreadable"]:
            sys.exit(1)
