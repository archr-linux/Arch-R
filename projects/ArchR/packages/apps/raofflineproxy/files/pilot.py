# SPDX-License-Identifier: GPL-3.0-only
"""ArcherOS control plane. Only serve imports the proxy, after selecting its home."""
from contextlib import redirect_stderr
import errno
import json
import logging
import os
from pathlib import Path
import re
import secrets
import signal
import socket
import sqlite3
import subprocess
import sys
import threading
import time

BASE = Path("/storage/.local/share/raofflineproxy")
CONFIG = Path("/storage/.config/system/configs/system.cfg")
RUN = Path("/run/archr-ra-offline")
UNIT = "archr-ra-offline.service"


def settings():
    values = {}
    if CONFIG.is_file():
        for line in CONFIG.read_text(errors="replace").splitlines():
            key, _, value = line.partition("=")
            if key.startswith("global.retroachievements"):
                values.setdefault(key.removeprefix("global.retroachievements").lstrip("."), value)
    return values


def valid(user):
    return re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,63}", user)


def account():
    cfg = settings()
    user, token = cfg.get("username", ""), cfg.get("token", "")
    if (cfg.get("") == cfg.get("offline") == "1" and cfg.get("hardcore", "0") == "0"
            and valid(user) and token):
        return user, token


def directory(user):
    if not valid(user):
        raise ValueError("invalid user")
    return BASE / user.lower()


def private_dir(folder):
    for path in (BASE, folder):
        if path.is_symlink():
            raise ValueError("unsafe directory")
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
        path.chmod(0o700)
    for path in folder.iterdir():
        if path.is_symlink():
            raise ValueError("unsafe data")
        path.chmod(0o700 if path.is_dir() else 0o600)


def read(path):
    return json.loads(path.read_text()) if path.is_file() else {}


def write(path, obj):
    temp = path.with_suffix(".new")
    temp.write_text(json.dumps(obj))
    temp.replace(path)


def status():
    user = settings().get("username", "")
    info = dict(user="", ready=False, game="", pending=0, last_sync=0, error="")
    if not valid(user):
        return info
    info["user"] = user
    folder = directory(user)
    db = folder / "proxy.sqlite3"
    try:
        if BASE.is_symlink() or folder.is_symlink() or db.is_symlink():
            raise ValueError("unsafe path")
        state = read(folder / "status.json")
        for key in ("ready", "game", "last_sync", "error"):
            if key in state:
                info[key] = state[key]
        # WAL is authoritative even if power failed before updating the UI.
        if db.exists():
            conn = sqlite3.connect(db.as_uri() + "?mode=ro", uri=True, timeout=1)
            try:
                info["pending"], stale = conn.execute(
                    "SELECT count(*),sum(status='stale') FROM pending_awards "
                    "WHERE status IN ('pending','stale')").fetchone()
                info["stale"] = stale or 0
                if stale and stale == info["pending"]:
                    info["error"] = "stale"
            finally:
                conn.close()
        else:
            info["ready"] = False
    except (OSError, ValueError, sqlite3.Error):
        info.update(error="storage", ready=False)
    if info["last_sync"]:
        stamp = time.localtime(info["last_sync"])
        info["today"] = stamp[:3] == time.localtime()[:3]
        info["sync_time"] = time.strftime("%H:%M" if info["today"] else "%Y-%m-%d %H:%M", stamp)
    return info


def eligible():
    active = account()
    if not active:
        return False
    if read(RUN / "game").get("user") == active[0]:
        return True
    state = status()
    return state["pending"] > state.get("stale", 0)


def control(*args):
    return subprocess.check_output(["systemctl", *args, UNIT], text=True,
                                   timeout=15, stderr=subprocess.DEVNULL).strip()


def prepare(user):
    active = account()
    if not active or user != active[0]:
        return 1
    RUN.mkdir(mode=0o700, exist_ok=True)
    private_dir(directory(user))
    game = RUN / "game"
    write(game, {"user": user})
    try:
        control("start")
        pid = int(control("show", "-p", "MainPID", "--value"))
        session = read(RUN / "session")
        if pid > 0 and pid == session.get("pid") and user == session.get("user"):
            print(session["nonce"])
            return 0
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    game.unlink(missing_ok=True)
    return 1


def serve():
    user, token = account()
    folder = directory(user)
    private_dir(folder)
    os.environ["RAOFFLINEPROXY_CONFIG_DIR"] = str(folder)
    logging.disable(logging.CRITICAL)
    from backend import AccountStorage, Server
    from contextlib import closing
    wake = threading.Event()
    signal.signal(signal.SIGUSR1, lambda *_: wake.set())
    nonce = secrets.token_hex(16)
    with closing(AccountStorage((user, token))) as db, Server(db, nonce) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        write(RUN / "session", dict(pid=os.getpid(), user=user, nonce=nonce))
        addr = os.environ["NOTIFY_SOCKET"]
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
            sock.sendto(b"READY=1", "\0" + addr[1:] if addr.startswith("@") else addr)
        delay, due = 15, 0
        try:
            while account() == (user, token):
                playing = (RUN / "game").exists()
                if not playing and not server.pending():
                    break
                # Avoid tying up the award lock with network I/O mid-game.
                if not playing and time.monotonic() >= due:
                    if db.rejected:
                        break
                    delay = 15 if server.sync() else min(delay * 2, 900)
                    due = time.monotonic() + delay
                if wake.wait(5):
                    wake.clear()
                    delay, due = 15, 0
        finally:
            server.shutdown()
            thread.join()
            (RUN / "session").unlink(missing_ok=True)
    return 0


def report_failure(exc):
    # Never format the exception, traceback, dynamic filenames or request data.
    # Only use known source locations from the packaged adapter.
    location = "unknown"
    trace = exc.__traceback__
    while trace:
        name = Path(trace.tb_frame.f_code.co_filename).name
        if name in ("pilot.py", "backend.py", "storage.py", "proxy_service.py", "config.py"):
            location = f"{name}:{trace.tb_lineno}"
        trace = trace.tb_next
    reason = next((kind.__name__ for kind in (
        PermissionError, FileNotFoundError, OSError, sqlite3.DatabaseError, sqlite3.Error,
        ImportError, ValueError, KeyError, TypeError, RuntimeError, Exception
    ) if isinstance(exc, kind)), "Exception")
    if isinstance(exc, OSError) and exc.errno in errno.errorcode:
        reason += " " + errno.errorcode[exc.errno]
    print(f"archr-ra-offline serve failed: {reason} at {location}", file=sys.stderr)


def main(action, *args):
    os.umask(0o077)
    if action == "status":
        print(json.dumps(status(), ensure_ascii=False))
    elif action == "eligible":
        return int(not eligible())
    elif action == "serve":
        # Keep upstream diagnostics (including socketserver tracebacks) private.
        try:
            with open(os.devnull, "w") as sink, redirect_stderr(sink):
                return serve()
        except Exception as exc:
            report_failure(exc)
            return 1
    elif action == "prepare":
        return prepare(*args)
    elif action == "reconcile":
        (RUN / "game").unlink(missing_ok=True)
        control("restart" if eligible() else "stop")
    elif action in ("finish", "retry"):
        if action == "finish":
            (RUN / "game").unlink(missing_ok=True)
        if eligible():
            control("start")
            control("kill", "--kill-whom=main", "--signal=USR1")
    else:
        return 2
    return 0


if __name__ == "__main__":
    sys.modules["pilot"] = sys.modules[__name__]
    try:
        sys.exit(main(*sys.argv[1:]))
    except Exception:
        # No traceback, upstream payload or system.cfg value in the journal.
        sys.exit(1)
