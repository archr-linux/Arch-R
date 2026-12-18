# SPDX-License-Identifier: GPL-3.0-only
"""Run against the staged package, with no internet or real credentials."""
import json
import os
from pathlib import Path
import socket
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import urlencode, parse_qs

import pilot

ROOT = Path(tempfile.mkdtemp())
os.umask(0o077)
pilot.CONFIG = ROOT / "system.cfg"
pilot.BASE = ROOT / "data"
pilot.RUN = ROOT / "run"
pilot.RUN.mkdir()
USER = "Archer"
TOKEN = "example-only-credential"
SESSION = "abcdef01" * 4
os.environ["RAOFFLINEPROXY_CONFIG_DIR"] = str(pilot.directory(USER))
import backend
from raofflineproxy import flusher, cache_keys, network

def configure(user=USER, token=TOKEN, hardcore=0, offline=1):
    pilot.CONFIG.write_text("global.retroachievements=1\n" + "".join(
        f"global.retroachievements.{key}={value}\n" for key, value in {
            "username": user, "token": token, "hardcore": hardcore, "offline": offline
        }.items()))

class ServiceStartup(unittest.TestCase):
    def test_sandbox_does_not_probe_foreign_firmware(self):
        from raofflineproxy import platforms
        # ProtectHome=yes and an empty CapabilityBoundingSet deny /home/ark
        # even to the service's root process on Python 3.13.
        with patch.object(platforms.darkos.PLATFORM, "detect",
                          side_effect=PermissionError(13, "protected", "/home/ark")):
            self.assertIs(platforms.current(), platforms.generic.PLATFORM)

    def test_serve_reports_only_safe_diagnostics(self):
        import contextlib
        import io
        import sys

        def broken():
            print(TOKEN, file=sys.stderr)
            raise PermissionError(13, TOKEN, "/private/" + USER)

        output = io.StringIO()
        with patch.object(pilot, "serve", broken), contextlib.redirect_stderr(output):
            self.assertEqual(pilot.main("serve"), 1)
        self.assertRegex(output.getvalue(),
                         r"^archr-ra-offline serve failed: PermissionError EACCES at pilot\.py:[0-9]+\n$")

    def test_serve_reports_storage_failure_without_message(self):
        import contextlib
        import io
        import sqlite3
        output = io.StringIO()
        with patch.object(pilot, "serve", side_effect=sqlite3.DatabaseError(TOKEN)), \
                contextlib.redirect_stderr(output):
            self.assertEqual(pilot.main("serve"), 1)
        self.assertIn("DatabaseError", output.getvalue())
        self.assertNotIn(TOKEN, output.getvalue())

    def test_service_keeps_sandbox_and_captures_errors(self):
        unit = (Path(pilot.__file__).parents[1] / "systemd/system" / pilot.UNIT).read_text()
        for line in ("ProtectHome=yes", "CapabilityBoundingSet=", "StandardError=journal",
                     "StandardOutput=null", "Type=notify"):
            self.assertIn(line, unit.splitlines())


class Pilot(unittest.TestCase):
    def setUp(self):
        configure()
        self.account = pilot.account()
        self.folder = pilot.directory(USER)
        pilot.private_dir(self.folder)
        for entry in self.folder.iterdir():
            if entry.is_file():
                entry.unlink()
        self.start()

    def start(self):
        self.db = backend.AccountStorage(self.account)
        self.server = backend.Server(self.db, SESSION)
        self.server.is_online = lambda: False
        self.server.refresh_reachability = lambda force_probe: True
        self.server.forward_to_upstream_result = lambda *a: ("network_error",)
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.db.close)

    def request(self, action, suffix="", **params):
        fields = {"r": action, "u": USER, "t": SESSION}
        fields.update(params)
        result = self.server.process_proxy_request("POST", "/dorequest.php",
            urlencode(fields) + suffix, {"User-Agent": "RetroArch/1.22.0"})
        self.assertNotIn(TOKEN.encode(), result)
        return json.loads(result.partition(b"\r\n\r\n")[2])

    def prime(self):
        data = {"login2": {"User": USER, "Token": TOKEN}, "achievementsets": {
            "GameId": 17, "Title": "Test", "Sets": [{"GameId": 17, "Achievements": [{"ID": 86}]}]},
            "startsession": {"Unlocks": []}}
        def fake(method, path, body, headers):
            form = parse_qs(body)
            self.assertEqual(form["t"], [TOKEN])
            text = json.dumps(dict(Success=True, **data[form["r"][0]]))
            return "success", 200, "OK", text.encode(), "application/json", text
        with patch.object(self.server, "forward_to_upstream_result", fake), \
                patch.object(self.server, "is_online", return_value=True):
            self.assertEqual(self.request("login2")["Token"], SESSION)
            self.request("achievementsets", m="ab"*16)
            self.request("startsession", g=17, h=0, m="ab"*16)
        self.assertTrue(pilot.status()["ready"])

    def queue(self):
        return self.request("awardachievement", a=86, h=0, m="ab"*16)["Success"]

    def test_restart_dedup_private_flush(self):
        self.prime()
        self.server.server_close()
        self.db.close()
        self.start()
        self.assertEqual(self.request("login2")["Token"], SESSION)
        self.assertEqual(self.request("achievementsets", m="ab"*16)["GameId"], 17)
        self.assertTrue(self.request("startsession", g=17, h=0, m="ab"*16)["Success"])
        self.assertTrue(self.queue() and self.queue())
        self.assertEqual(pilot.status()["pending"], 1)
        self.assertTrue(flusher.verify_chain(self.db.get_pending_awards())[0])
        self.server.server_close()
        self.db.close()
        self.start()
        self.assertEqual(self.folder.stat().st_mode & 0o777, 0o700)
        for path in self.folder.rglob("*"):
            if path.is_file():
                self.assertEqual(path.stat().st_mode & 0o777, 0o600)
                for value in (TOKEN, SESSION):
                    self.assertNotIn(value.encode(), path.read_bytes())
        with patch.object(flusher, "refresh_game_patch", return_value='{"PatchData":{"Achievements":[{"ID":86}]}}'), \
             patch.object(flusher, "http_post", return_value=(200,"OK",'{"Success":true}')) as post, \
             patch.object(flusher, "cache_unlocks"), patch.object(flusher, "cache_session"), \
             patch.object(flusher.time, "sleep"):
            self.server.sync()
            self.server.sync()
            post.assert_called_once()
            self.assertIn("RAOfflineProxy", post.call_args.kwargs["headers"]["User-Agent"])
            self.assertEqual(parse_qs(post.call_args.args[1])["t"], [TOKEN])
        self.assertEqual(pilot.status()["pending"], 0)
        self.assertGreater(pilot.status()["last_sync"], 0)

    def test_casual_only(self):
        self.assertFalse(self.queue())
        self.prime()
        for fields in [dict(h=1), dict(u="Other"), dict(t="wrong"), dict(p="password"),
                       dict(suffix="&h=1"), dict(a=99)]:
            self.assertFalse(self.request("awardachievement", **dict({"h":0, "a":86}, **fields))["Success"])
        self.assertFalse(self.request("submitlbentry")["Success"])
        self.assertEqual(self.db.get_pending_awards(), [])
        self.assertFalse(self.request("achievementsets", m="bb"*16)["Success"])
        self.assertFalse(pilot.status()["ready"])

    def test_pause_and_switch(self):
        self.prime()
        self.assertTrue(self.queue())
        with patch.object(flusher, "flush_pending_awards") as flush:
            for changes in [dict(hardcore=1),dict(offline=0),dict(token=""),dict(user="../Archer")]:
                configure(**changes)
                self.assertIsNone(pilot.account())
                self.server.sync()
            configure(user="Other")
            self.server.sync()
            self.assertEqual(pilot.status()["pending"], 0)
            self.assertFalse(self.queue())
            flush.assert_not_called()
        configure()
        self.assertEqual(pilot.status()["pending"], 1)

    def test_auth_and_clock(self):
        self.prime()
        self.queue()
        with patch.object(flusher,"refresh_and_load_achievement_ids",return_value=({86},[],{86:17})), \
             patch.object(flusher,"http_post",return_value=(401,"No","")) as post:
            with patch.object(backend.time, "time", return_value=10):
                self.server.sync()
                self.assertEqual(pilot.status()["error"], "clock")
                post.assert_not_called()
            self.server.sync()
            self.server.sync()
            post.assert_called_once()
        self.assertEqual(pilot.status()["error"], "auth")
        self.assertEqual(pilot.status()["pending"], 1)
        self.assertFalse(pilot.status()["last_sync"])

    def test_full_and_retired(self):
        self.prime()
        with patch.object(self.db, "upsert_pending_award", side_effect=OSError("full")):
            self.assertFalse(self.queue())
        self.assertTrue(self.queue())
        with patch.object(flusher, "refresh_and_load_achievement_ids", return_value=(set(),[],{86:17})), \
             patch.object(flusher, "http_post") as post:
            self.server.sync()
            post.assert_not_called()
        self.assertEqual(len(self.db.get_pending_awards()), 1)
        self.assertEqual(pilot.status()["error"], "stale")

    def test_bind_and_tls(self):
        self.assertEqual(self.server.server_address, ("127.0.0.1",47861))
        with self.assertRaises(OSError):
            backend.Server(self.db, SESSION)
        self.assertTrue(network.configured_ssl_context().check_hostname)

    def test_prepare_and_notify(self):
        import contextlib
        import http.client
        import io
        import subprocess
        import sys
        self.server.server_close()
        self.db.close()
        self.assertFalse(pilot.eligible())
        pilot.write(pilot.RUN / "game", {"user": USER})
        self.assertTrue(pilot.eligible())
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as notify:
            notify.bind(str(ROOT / "ready"))
            notify.settimeout(4)
            # A real listener and notify socket, with no systemd or external network.
            script = """
import pilot,os,sys
from pathlib import Path
root = Path(sys.argv[1])
pilot.RUN, pilot.CONFIG, pilot.BASE = root/'run', root/'system.cfg', root/'data'
os.environ['NOTIFY_SOCKET'] = str(root/'ready')
from raofflineproxy import proxy_service
proxy_service.probe_retroachievements = lambda *a,**kw: False
sys.exit(pilot.main('serve'))
"""
            child = subprocess.Popen([sys.executable, "-B", "-c", script, str(ROOT)])
            try:
                self.assertEqual(notify.recv(256), b"READY=1")
                out = io.StringIO()
                with patch.object(pilot, "control", side_effect=["", str(child.pid)]), \
                     contextlib.redirect_stdout(out):
                    self.assertEqual(pilot.prepare(USER), 0)
                nonce = out.getvalue().strip()
                self.assertRegex(nonce, r"^[0-9a-f]{32}$")
                conn = http.client.HTTPConnection("127.0.0.1", 47861, timeout=3)
                conn.request("POST", "/dorequest.php", "r=startsession&h=1&u=Archer&t=" + nonce,
                             {"User-Agent": "RetroArch/1.22"})
                self.assertEqual(conn.getresponse().status, 403)
                conn.close()
                with patch.object(pilot, "control", side_effect=["", str(child.pid + 1)]):
                    self.assertEqual(pilot.prepare(USER), 1)
                child.send_signal(pilot.signal.SIGUSR1)
                self.assertEqual(child.wait(4), 0)
            finally:
                child.kill()
                child.wait()
                (pilot.RUN / "game").unlink(missing_ok=True)

    def test_drop_and_rate_limit(self):
        from raofflineproxy import rate_limit
        self.prime()
        self.queue()
        with patch.object(flusher, "refresh_and_load_achievement_ids",return_value=({86},[],{86:17})), \
             patch.object(flusher, "http_post", side_effect=ConnectionError("dropped")) as post:
            self.assertFalse(self.server.sync())
            self.assertEqual(pilot.status()["pending"], 1)
            rate_limit.on_rate_limited(900000)
            self.addCleanup(rate_limit.reset_for_tests)
            self.assertFalse(self.server.sync())
            post.assert_called_once()

    def test_corrupt_storage_and_permissions(self):
        self.prime()
        self.queue()
        self.server.server_close()
        self.db.close()
        db = self.folder / "proxy.sqlite3"
        data = db.read_bytes()
        db.write_bytes(b"invalid")
        self.assertEqual(pilot.status()["error"], "storage")
        self.assertEqual(db.read_bytes(), b"invalid")
        db.write_bytes(data)
        db.chmod(0o644)
        pilot.private_dir(self.folder)
        self.assertEqual(db.stat().st_mode & 0o777, 0o600)
        self.assertEqual(pilot.status()["pending"], 1)
        (self.folder / "invalid").symlink_to(pilot.CONFIG)
        self.addCleanup((self.folder / "invalid").unlink)
        with self.assertRaises(ValueError):
            pilot.private_dir(self.folder)

    def test_unverified_login_and_stale_credentials(self):
        self.prime()
        self.queue()
        with patch.object(self.server, "forward_to_upstream_result", return_value=(
                "http_error", 401, "Unauthorized", b'{}', "application/json", "{}")):
            self.assertFalse(self.request("login2")["Success"])
        self.assertEqual(pilot.status()["error"], "auth")
        self.assertFalse(self.request("login2")["Success"])
        self.server.server_close()
        self.db.close()
        self.start()
        self.assertTrue(self.db.rejected)
        configure(token="fresh-credential")
        self.assertIsNone(self.db.load_login_credentials())
        self.assertEqual(pilot.status()["pending"], 1)

if __name__ == "__main__":
    unittest.main()
