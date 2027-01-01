"""Safety regressions. All candidate paths resolve under a fresh private tree."""

import contextlib
import errno
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest
from unittest.mock import patch


def module(name):
    src = Path(__file__).resolve().parents[1] / "lib" / (name + ".py")
    spec = importlib.util.spec_from_file_location(name, src)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


fs, report = module("fs"), module("report")
DEB = b"!<arch>\ndebian-binary\n"
DAY = 86400


class Guards(unittest.TestCase):
    def test_literal_subtrees(self):
        self.assertTrue(fs.excluded("/one/two", ["/one"]))
        self.assertTrue(fs.excluded("/root", ["/"]))
        self.assertFalse(fs.excluded("/one-more", ["/one"]))
        self.assertFalse(fs.excluded("/one/two", ["/one/*"]))

    def test_formatting(self):
        text = report.printable('bad\tname"\n\x1b[2J\x7f\u202e')
        self.assertTrue(text.isprintable())
        self.assertNotIn("\x1b", text)
        self.assertEqual(report.threshold("1G"), 1024**3)

    def test_preview_limit_does_not_change_the_plan_or_estimate(self):
        files = {f"/example/{n}.tmp": {"bytes": n} for n in (3, 5, 7)}
        group = dict(status="planned", days=14, files=files, bytes=15, skipped={})
        with tempfile.TemporaryDirectory() as temp:
            for name in ("before", "after"):
                (Path(temp) / name).write_text(json.dumps(report.snapshot()))
            (Path(temp) / "external").write_text("docker\tplanned\t168h\n")
            (Path(temp) / "plan").write_text(json.dumps({"tmp": group}))
            data = report.collect(temp, "2", "dry-run", "debian", "apt", "0", "1")
        action, docker = data["actions"]
        self.assertEqual(action["candidates"], 3)
        self.assertTrue(action["preview_truncated"])
        self.assertEqual(action["preview"], [{"path": "/example/7.tmp", "bytes": 7}])
        self.assertIsNone(docker["estimated_bytes"])
        self.assertEqual(data["estimated_bytes"], 15)
        self.assertEqual(data["unknown_estimates"], 1)
        with contextlib.redirect_stdout(io.StringIO()) as rows:
            report.rows(data)
        self.assertIn("truncated\t1\t3", rows.getvalue())

    def test_missing_mount_id_is_an_error(self):
        with patch("builtins.open", return_value=io.StringIO("pos:\t123\n")):
            with self.assertRaises(OSError):
                fs.mount_id(1)

    def test_mount_counters_obey_exclusions_and_skip_network_filesystems(self):
        mounts = {"/var": "nfs4", "/var/log": "xfs", "/tmp": "tmpfs", "/home": "ext4"}
        self.assertFalse(list(report.volume_stats(mounts, ["/tmp"])))
        volumes = list(report.volume_stats(mounts, []))
        self.assertEqual([x["path"] for x in volumes], ["/tmp"])
        self.assertIn("available_bytes", volumes[0])
        self.assertIn("total_inodes", volumes[0])

    def test_config_ancestor_and_content(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "policy"
            path.write_text("lang=en\n")
            path.chmod(0o600)
            with contextlib.redirect_stdout(io.StringIO()) as out:
                fs.read_config(str(path))
            self.assertEqual(out.getvalue(), "lang=en\n")
            link = path.parent / "other"
            link.symlink_to(path)
            with self.assertRaises(OSError):
                fs.read_config(str(link))
            os.chmod(temp, 0o777)
            with self.assertRaises(OSError):
                fs.read_config(str(path))


@unittest.skipUnless(os.geteuid() == 0, "root-owned Linux fixtures")
class FilePolicy(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory(prefix="ac-fixture-")
        self.addCleanup(workspace.cleanup)
        self.root = Path(workspace.name)
        self.assertNotEqual(self.root.resolve(), Path("/"))
        self.override = patch.object(fs, "ROOT", str(self.root))
        self.override.start()
        self.addCleanup(self.override.stop)
        self.apt = self.root / fs.ARCHIVES[1:]
        self.apt.mkdir(parents=True)
        (self.apt / "lock").touch()
        self.future = time.time() + 40 * DAY

    def scan(self, prior=None, kind="apt", exclude=()):
        action = "cache" if kind in ("apt", "dnf", "pacman") else kind
        self.assertEqual(Path(fs.ROOT), self.root)
        with patch.object(fs.time, "time", return_value=self.future):
            return fs.scan(action, kind, 30, exclude, set(), prior)

    def package(self, name="demo_1_all.deb"):
        p = self.apt / name
        p.write_bytes(DEB + b"fixture")
        return p

    def test_preview_apply_and_repeat(self):
        p = self.package()
        plan = self.scan()
        self.assertTrue(p.exists())
        self.assertEqual(plan["bytes"], p.stat().st_blocks * 512)
        self.assertEqual(len(plan["files"]), 1)
        added = self.package("new_2_all.deb")
        result = self.scan(plan["files"])
        self.assertEqual(result["status"], "done")
        self.assertFalse(p.exists())
        self.assertTrue(added.exists())
        self.assertEqual(self.scan(plan["files"])["status"], "partial")
        self.assertEqual(len(self.scan()["files"]), 1)

    def test_duplicate_actions_and_sparse_allocation(self):
        p = self.package()
        with p.open("ab") as out:
            out.truncate(128 * 1024**2)
        with contextlib.redirect_stdout(io.StringIO()) as out, patch.object(fs.time, "time", return_value=self.future):
            code = fs.plan(["cache,cache", "apt", "30", "14", "30", "30", "30"], False)
        self.assertEqual(code, 0)
        data = json.loads(out.getvalue())
        self.assertEqual(list(data), ["cache"])
        self.assertEqual(data["cache"]["bytes"], p.stat().st_blocks * 512)
        self.assertLess(data["cache"]["bytes"], p.stat().st_size)

    def test_age_uses_change_time_for_newly_downloaded_old_archives(self):
        p = self.package()
        os.utime(p, (1, 1))
        self.future = time.time()
        self.assertFalse(self.scan()["files"])

    def test_excluded_protected_and_unrelated_data_survive(self):
        p = self.package()
        keep = [self.package("keep_1_all.deb"), self.package("config.bak"), self.package("other.txt")]
        hard = self.package("hard_2_all.deb")
        os.link(hard, self.root / "shared")
        keep.append(hard)
        invalid = self.package("notes_2_all.deb")
        invalid.write_text("not a package")
        keep.append(invalid)
        link = self.apt / "link_3_all.deb"
        link.symlink_to(p)
        os.mkfifo(self.apt / "pipe_1_all.deb")
        for path in ("etc/ssh/ssh_host_rsa_key", "var/log/syslog", "var/lib/mysql/base.ibd",
                     "var/lib/docker/volumes/test/_data/info", "var/backups/cache.deb",
                     "root/.ssh/id_ed25519", "home/a/notes", "tmp/old.txt", "boot/vmlinuz"):
            f = self.root / path
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_bytes(b"untouched")
            keep.append(f)
        before = {f: f.read_bytes() for f in keep}
        excluded = [fs.ARCHIVES + "/" + keep[0].name]
        plan = self.scan(exclude=excluded)
        self.assertEqual(len(plan["files"]), 1)
        self.scan(plan["files"], exclude=excluded)
        self.assertFalse(p.exists())
        self.assertTrue(link.is_symlink())
        self.assertEqual({f: f.read_bytes() for f in keep}, before)

    def test_active_file_changed_file_and_late_symlink(self):
        active = self.package("active_1_all.deb")
        changed = self.package("changed_1_all.deb")
        swapped = self.package("swapped_1_all.deb")
        original = self.package("removed_1_all.deb")
        plan = self.scan()
        changed.write_bytes(DEB + b"changed")
        swapped.unlink()
        swapped.symlink_to(active)
        with active.open("rb"):
            result = self.scan(plan["files"])
        self.assertEqual(result["status"], "partial")
        self.assertEqual(len(result["files"]), 1)
        self.assertTrue(active.exists() and changed.exists() and swapped.is_symlink())
        self.assertFalse(original.exists())

    def test_untrusted_parent_and_symlinked_ancestor(self):
        self.package()
        self.apt.chmod(0o777)
        self.assertEqual(self.scan()["status"], "partial")
        self.apt.chmod(0o755)
        plan = self.scan()
        outside = self.root / "elsewhere"
        self.apt.rename(outside)
        self.apt.symlink_to(outside, target_is_directory=True)
        self.assertEqual(self.scan(plan["files"])["status"], "partial")
        self.assertTrue((outside / "demo_1_all.deb").exists())

    def test_apt_lock_contention(self):
        p = self.package()
        plan = self.scan()
        with patch.object(fs.fcntl, "lockf", side_effect=OSError(errno.EAGAIN, "busy")):
            result = self.scan(plan["files"])
        self.assertEqual(result["status"], "partial")
        self.assertTrue(p.exists())

    def test_partial_apply_blocks_later_groups(self):
        self.package()
        spool = self.root / fs.SPOOL[1:]
        spool.mkdir(parents=True, mode=0o700)
        candidate = spool / "later.tmp"
        candidate.write_text("untouched")
        args = ["cache,tmp", "apt", "30", "14", "30", "30", "30"]
        with patch.object(fs.time, "time", return_value=self.future), \
                patch.object(fs.signal, "signal"), patch.object(fs.sys, "stdin", io.StringIO()) as source:
            with contextlib.redirect_stdout(source):
                self.assertEqual(fs.plan(args, False), 0)
            self.assertIn("/var/tmp/autoclean-expired/later.tmp", source.getvalue())
            source.seek(0)
            (self.apt / "lock").unlink()
            with contextlib.redirect_stdout(io.StringIO()) as out:
                self.assertEqual(fs.plan(args, True), 1)
            self.assertEqual(list(json.loads(out.getvalue())), ["cache"])
        self.assertEqual(candidate.read_text(), "untouched")

    def test_mount_id_change_skips_subtree(self):
        self.package()
        with patch.object(fs, "mount_id", side_effect=[1, 1, 2]):
            self.assertEqual(self.scan()["status"], "partial")

    @unittest.skipUnless(os.environ.get("AUTOCLEAN_DISPOSABLE_VM") == "1", "requires disposable VM mount namespace")
    def test_real_bind_mount(self):
        origin = self.root / "mount-source"
        origin.mkdir()
        (origin / "sentinel_1_all.deb").write_bytes(DEB)
        subprocess.run(["mount", "--bind", origin, self.apt], check=True)
        try:
            self.assertEqual(self.scan()["status"], "partial")
            self.assertFalse(self.scan({})["files"])
            self.assertTrue((origin / "sentinel_1_all.deb").exists())
        finally:
            subprocess.run(["umount", self.apt], check=True)

    def test_incomplete_plan_on_read_error(self):
        self.package()
        with patch.object(fs, "check_file", side_effect=OSError(errno.EIO, "io")):
            self.assertEqual(self.scan()["status"], "partial")

    def test_spool_requires_private_root_directory(self):
        spool = self.root / fs.SPOOL[1:]
        spool.mkdir(parents=True, mode=0o700)
        tmp = spool / "expired.tmp"
        tmp.write_text("discardable")
        p = spool / "database.sql.tmp"
        p.touch()
        q = spool.parent / "private.tmp"
        q.touch()
        plan = self.scan(kind="tmp")
        self.assertEqual(len(plan["files"]), 1)
        spool.chmod(0o755)
        self.assertEqual(self.scan(plan["files"], "tmp")["status"], "partial")
        self.assertTrue(tmp.exists())
        spool.chmod(0o700)
        self.scan(plan["files"], "tmp")
        self.assertFalse(tmp.exists())
        self.assertTrue(p.exists() and q.exists())

    def test_spool_rechecks_access_time_under_lease(self):
        spool = self.root / fs.SPOOL[1:]
        spool.mkdir(parents=True, mode=0o700)
        candidate = spool / "recently_read.tmp"
        candidate.write_text("still in use")
        # A read can advance atime without changing any field in identity().
        with fs.directory(fs.SPOOL) as fd, self.assertRaises(PermissionError):
            fs.check_file(fd, candidate.name, candidate.stat(), True, fs.SPOOL, time.time() - DAY)
        self.assertTrue(candidate.exists())

    def test_pacman_keeps_two_recognized_unexcluded_archives(self):
        arch = self.root / "var/cache/pacman/pkg"
        arch.mkdir(parents=True)
        for i in range(5):
            file = arch / f"demo-2.{i}-1-x86_64.pkg.tar.zst"
            file.write_bytes(fs.MAGIC["zst"] if i < 4 else b"corrupt")
            os.utime(file, (i + 1, i + 1))
        exclude = ["/var/cache/pacman/pkg/demo-2.3-1-x86_64.pkg.tar.zst"]
        plan = self.scan(kind="pacman", exclude=exclude)
        self.assertEqual(list(plan["files"]), ["/var/cache/pacman/pkg/demo-2.0-1-x86_64.pkg.tar.zst"])
        self.assertEqual(self.scan(plan["files"], "pacman", exclude)["status"], "done")
        self.assertEqual(len(list(arch.iterdir())), 4)

    def test_rpm_archive_and_pacman_retention(self):
        d = self.root / "var/cache/dnf/baseos-1234567890abcdef/packages"
        d.mkdir(parents=True)
        (d / "bash-5.0-1.el9.x86_64.rpm").write_bytes(fs.MAGIC["rpm"])
        self.assertEqual(len(self.scan(kind="dnf")["files"]), 1)
        arch = self.root / "var/cache/pacman/pkg"
        arch.mkdir(parents=True)
        for i in range(4):
            path = arch / f"demo-bin-2.{i}-1-x86_64.pkg.tar.zst"
            path.write_bytes(fs.MAGIC["zst"])
            os.utime(path, (i + 1, i + 1))
        plan = self.scan(kind="pacman")
        self.assertEqual(len(plan["files"]), 2)
        lock = self.root / "var/lib/pacman/db.lck"
        lock.parent.mkdir(parents=True)
        lock.touch()
        self.assertEqual(self.scan(plan["files"], "pacman")["status"], "partial")
        self.assertEqual(len(list(arch.iterdir())), 4)

    def test_only_recognized_rotations_and_systemd_dumps(self):
        log = self.root / "var/log"
        log.mkdir()
        for name in ("syslog", "syslog.1", "syslog.2.gz", "backup.gz", "myapp.log.2.gz"):
            (log / name).write_bytes(fs.MAGIC["gz"])
        self.assertEqual(list(self.scan(kind="logs")["files"]), ["/var/log/syslog.2.gz"])
        d = self.root / "var/lib/systemd/coredump"
        d.mkdir(parents=True)
        (d / "crash.sql").touch()
        (d / ("core.proc.0." + "a" * 32 + ".124.116700000.zst")).write_bytes(fs.MAGIC["zst"])
        self.assertEqual(len(self.scan(kind="dumps")["files"]), 1)

    def journal_fixture(self):
        machine = "1" * 32
        directory = self.root / fs.JOURNAL[1:] / machine
        directory.mkdir(parents=True)
        (self.root / "etc").mkdir()
        (self.root / "etc/machine-id").write_text(machine + "\n")
        (directory / "system.journal").write_bytes(b"live")
        archived = directory / ("system@" + "2" * 32 + "-0000000000000001-0000000000000002.journal")
        archived.write_bytes(b"LPKSHHRH" + bytes(8) + b"\x02")
        return machine, archived

    def test_journal_requires_old_tail_and_local_machine(self):
        machine, archived = self.journal_fixture()
        entry = {"__REALTIME_TIMESTAMP": str(int(time.time() * 1_000_000)), "_MACHINE_ID": machine}
        with patch.object(fs.os, "access", return_value=True), patch.object(fs.subprocess, "run") as reader:
            reader.return_value.stdout = json.dumps(entry).encode()
            plan = self.scan(kind="journal")
            self.assertEqual(len(plan["files"]), 1)
            self.assertIn("--lines=1", reader.call_args[0][0])
            self.assertFalse(any("vacuum" in arg for arg in reader.call_args[0][0]))
            mixed = dict(entry, __REALTIME_TIMESTAMP=str(int(self.future * 1_000_000)))
            for bad in [mixed, dict(entry, _MACHINE_ID="3" * 32)]:
                reader.return_value.stdout = json.dumps(bad).encode()
                self.assertEqual(self.scan(plan["files"], "journal")["status"], "partial")
                self.assertTrue(archived.exists())
            reader.return_value.stdout = json.dumps(entry).encode()
            self.assertEqual(self.scan(plan["files"], "journal")["status"], "done")
            self.assertFalse(archived.exists())
            self.assertEqual((archived.parent / "system.journal").read_bytes(), b"live")

    def test_journal_exclusions_links_and_online_state_fail_closed(self):
        machine, archived = self.journal_fixture()
        with patch.object(fs.os, "access", return_value=True), patch.object(fs.subprocess, "run") as reader:
            exclude = [fs.JOURNAL + "/" + machine + "/system.journal"]
            self.assertEqual(self.scan(kind="journal", exclude=exclude)["status"], "excluded")
            archived.write_bytes(b"LPKSHHRH" + bytes(8) + b"\x01")
            self.assertFalse(self.scan(kind="journal")["files"])
            (archived.parent / "link.journal").symlink_to(archived)
            self.assertEqual(self.scan(kind="journal")["status"], "partial")
            reader.assert_not_called()
        self.assertTrue(archived.exists())


if __name__ == "__main__":
    unittest.main()
