"""Exercise an actual pseudo-terminal with only read-only keystrokes."""

import errno
import fcntl
import json
import os
from pathlib import Path
import pty
import select
import signal
import struct
import sys
import termios
import time

APP = Path(__file__).resolve().parents[1] / "autoclean"


def session(record=False, narrow=False):
    width, height = (38, 22) if narrow else (78, 24)
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", height, width, 0, 0))
    pid = os.fork()
    if pid == 0:
        os.close(master)
        os.setsid()
        fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
        for fd in (0, 1, 2):
            os.dup2(slave, fd)
        os.close(slave)
        os.environ["TERM"] = "xterm-256color"
        if narrow:
            os.environ["NO_COLOR"] = "1"
        os.execv(APP, [str(APP)] + (["--interactive", "--lang", "ru"] if narrow else []))
    os.close(slave)
    start = time.monotonic()
    events = []
    pending = b""

    def until(expected):
        nonlocal pending
        deadline = time.monotonic() + 90
        while expected.encode() not in pending:
            if time.monotonic() >= deadline:
                raise TimeoutError((expected, pending[-500:]))
            if not select.select([master], [], [], 1)[0]:
                continue
            try:
                buf = os.read(master, 16384)
            except OSError as exc:
                if exc.errno != errno.EIO:
                    raise
                buf = b""
            if not buf:
                raise EOFError((expected, pending[-500:]))
            pending += buf
            events.append((time.monotonic() - start, buf))
        pending = pending.split(expected.encode(), 1)[1]

    def send(key):
        if record:
            time.sleep(1.0)
        os.write(master, key)

    try:
        until("Перед изменениями" if narrow else "Review the plan")
        if narrow:
            send(b"\x1b[A")
            until("› Выход")
            send(b"\r")
        else:
            send(b"\x1b[B")
            until("› Preview safe actions")
            until("Review the plan")
            send(b"\r")
            until("Read only. No cleanup.")
            until("Estimated file space")
            until("Enter to return")
            if record:
                time.sleep(2)
            send(b"\r")
            until("Review the plan")
            send(b"q")
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            done, code = os.waitpid(pid, os.WNOHANG)
            if done:
                pid = None
                assert code == 0, code
                break
            time.sleep(0.02)
        else:
            raise TimeoutError("menu did not exit")
    finally:
        if pid:
            os.kill(pid, signal.SIGTERM)
            os.waitpid(pid, 0)
        os.close(master)
    stream = b"".join(data for _, data in events)
    if narrow:
        assert b"\x1b[1;36m" not in stream and b"\x1b[32m" not in stream
    if record:
        print(json.dumps({"version": 2, "width": width, "height": height}))
        # Coalesce writes from a single repaint, preserving the original bytes.
        chunk = b""
        last = 0
        offset = None
        for t, data in events:
            if t - last > 0.30 and chunk:
                if offset is None:
                    offset = last
                print(json.dumps([last - offset, "o", chunk.decode()]))
                chunk = b""
            chunk += data
            last = t
        if chunk:
            print(json.dumps([last - (offset or 0), "o", chunk.decode()]))


if __name__ == "__main__":
    if sys.argv[1:] == ["--record"]:
        session(record=True)
    else:
        session()
        session(narrow=True)
        print("PTY preview, arrow keys, Enter, narrow Russian menu and NO_COLOR passed")
