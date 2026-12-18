#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Linux host regression test. Watch real rename/delete events, including a
# transient unlink that a comparison of the final file alone would miss.
set -eu
python3 - "$(dirname "$0")/../sources/scripts/wifictl" <<'PY'
import ctypes
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest

script = Path(sys.argv.pop()).read_text()
script = (script.replace(". /etc/profile", ". ./profile")
          .replace("/sys/class/net", "$PWD/net")
          .replace("/run/", "$PWD/run/")
          .replace("/var/lib/iwd", "$PWD/iwd")
          .replace("/var/log/wifictl.log", "$PWD/log")
          .replace("/usr/bin/iwd_get-networks", "get_list"))
profile = r"""
get_setting() {
    case "$1" in
        wifi.ssid) echo LabSSID ;;
        wifi.key) echo "$KEY" ;;
        wifi.adhoc.channel) echo 6 ;;
    esac
}
del_setting() { :; }
sleep() { :; }
iw() { :; }
pidof() { return 0; }
timeout() {
    case " $* " in
        *" device list "*) echo wlan0 ;;
        *" scan "*)
            echo scan >> calls
            if [ "$CASE" = cancel ]; then exit 143; fi
            if [ "$CASE" = late ] && [ ! -e iwd/LabSSID.psk ]; then
                printf '[Security]\nPassphrase=synthetic\n[Settings]\nHidden=true\n' > iwd/LabSSID.psk
            fi
            [ "$CASE" != busy ] && [ "$CASE" != busy_visible ] ;;
        *" connect-hidden "*)
            echo hidden >> calls
            if [ "$CASE" = hidden_failure ]; then return 1; fi
            [ ! -e iwd/LabSSID.psk ] && [ ! -e iwd/LabSSID.open ] || return 1
            touch joined ;;
        *" disconnect "*) echo disconnect >> calls; rm -f joined ;;
        *" connect "*) echo connect >> calls; touch joined ;;
        *" show "*)
            if [ -e joined ]; then
                printf 'State connected\nConnected network LabSSID\n'
            elif [ "$CASE" = associating ]; then
                echo 'State connecting'
                touch joined
            else
                echo 'State disconnected'
            fi
            if [ "$CASE" = scanning ]; then echo 'Scanning yes'; else echo 'Scanning no'; fi ;;
    esac
}
get_list() {
    case "$CASE" in
        bus) return 1 ;;
        miss|busy|scanning|hidden_failure|late) return 0 ;;
        similar) echo LabSSID2; return 0 ;;
    esac
    if [ "$1" = --detail ]; then printf 'LabSSID\twpa2\t90\t0\t1\n'; else echo LabSSID; fi
}
mv() {
    if [ "$CASE" = rename_error ]; then return 1; fi
    command mv "$@"
}
"""
libc = ctypes.CDLL(None, use_errno=True)
events = {8: "CLOSE_WRITE", 64: "MOVED_FROM", 128: "MOVED_TO", 512: "DELETE"}
saved = "[Security]\nPassphrase=synthetic\n[Settings]\nHidden=true\nAutoConnect=false\n"


class Reconnect(unittest.TestCase):
    def attempt(self, case, *args, key="synthetic", initial=saved, suffix="psk", status=0):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        (root / "net/wlan0").mkdir(parents=True)
        (root / "profile").write_text(profile)
        folder = root / "iwd"
        folder.mkdir()
        path = folder / ("LabSSID." + suffix)
        if initial is not None:
            path.write_text(initial)
        if case == "joined":
            (root / "joined").touch()
        fd = libc.inotify_init1(os.O_NONBLOCK)
        self.assertGreaterEqual(fd, 0)
        self.addCleanup(os.close, fd)
        self.assertGreaterEqual(libc.inotify_add_watch(fd, os.fsencode(folder), sum(events)), 0)
        result = subprocess.run(["bash", "-c", script, "wifictl", "connect", *args],
                                cwd=root, env=dict(PATH="/usr/bin:/bin", CASE=case, KEY=key),
                                text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, status, result.stderr)
        try:
            data = os.read(fd, 65536)
        except BlockingIOError:
            data = b""
        self.changes, self.temps = [], []
        while data:
            _, mask, _, n = struct.unpack_from("iIII", data)
            name = os.fsdecode(data[16:16+n].rstrip(b"\0"))
            if name in ("LabSSID.psk", "LabSSID.open"):
                self.changes.append((name, events[mask]))
            elif mask == 8:
                self.temps.append(name)
            data = data[16+n:]
        calls = root / "calls"
        self.calls = calls.read_text().splitlines() if calls.exists() else []
        return path

    def test_rejoin_keeps_settings_even_without_a_cfg_key(self):
        for key in ("", "different", "short", "synthetic"):
            with self.subTest(key=key):
                path = self.attempt("visible", key=key)
                self.assertEqual(self.changes, [])
                self.assertEqual(path.read_text(), saved)
                self.assertIn("connect", self.calls)
                self.assertNotIn("disconnect", self.calls)

    def test_missing_saved_network_never_reprovisions(self):
        for case in ("miss", "busy", "bus", "similar", "scanning"):
            for args in ((), ("LabSSID", "synthetic")):
                with self.subTest(case=case, args=args):
                    path = self.attempt(case, *args, status=1)
                    self.assertEqual(self.changes, [])
                    self.assertEqual(path.read_text(), saved)
                    self.assertEqual(set(self.calls), {"scan"})

    def test_saved_open_and_raw_key_are_also_known(self):
        for suffix, key, content in (("open", "", "[Security]\n"),
                                     ("psk", "a"*64, "[Security]\nPreSharedKey="+"a"*64+"\n")):
            with self.subTest(suffix=suffix):
                self.attempt("miss", "LabSSID", key, suffix=suffix, initial=content, status=1)
                self.assertEqual(self.changes, [])
                self.assertNotIn("hidden", self.calls)

    def test_profile_saved_by_iwd_during_scan_is_not_removed(self):
        path = self.attempt("late", "LabSSID", "synthetic", initial=None, status=1)
        self.assertEqual(self.changes, [("LabSSID.psk", "CLOSE_WRITE")])
        self.assertIn("Hidden=true", path.read_text())
        self.assertNotIn("hidden", self.calls)

    def test_a_busy_scan_does_not_erase_an_explicit_change_target(self):
        path = self.attempt("busy", "LabSSID", "changed1", status=1)
        self.assertEqual(path.read_text(), saved)
        self.assertEqual(self.changes, [])
        self.assertNotIn("hidden", self.calls)

    def test_new_network_joins_when_iwd_refuses_our_scan(self):
        # A slow USB radio (AIC8800DC) keeps iwd busy with its own scans:
        # every request of ours is refused, but iwd's list has the network.
        path = self.attempt("busy_visible", "LabSSID", "synthetic", initial=None)
        self.assertEqual(path.read_text(), "[Security]\nPassphrase=synthetic\n")
        self.assertIn("connect", self.calls)
        self.assertNotIn("hidden", self.calls)

    def test_new_network_unconfirmed_by_scan_still_gets_its_profile(self):
        # Without a profile iwd has nothing to join on its own: waiting for
        # its periodic scan would leave a new network unjoined forever.
        for case in ("busy", "bus", "scanning"):
            with self.subTest(case=case):
                path = self.attempt(case, "LabSSID", "synthetic", initial=None)
                self.assertEqual(path.read_text(), "[Security]\nPassphrase=synthetic\n")
                self.assertIn("connect", self.calls)
                self.assertNotIn("hidden", self.calls)

    def test_autoconnect_has_priority(self):
        for case in ("joined", "associating"):
            with self.subTest(case=case):
                self.attempt(case)
                self.assertEqual(self.calls, [])
                self.assertEqual(self.changes, [])

    def test_only_a_confirmed_miss_can_provision_hidden(self):
        for case in ("busy", "bus", "scanning"):
            with self.subTest(case=case):
                self.attempt(case, "LabSSID", "synthetic", initial=None)
                self.assertNotIn("hidden", self.calls)
        self.attempt("miss", initial=None, status=1)
        self.assertNotIn("hidden", self.calls)
        self.attempt("miss", "LabSSID", "synthetic", initial=None)
        self.assertIn("hidden", self.calls)
        self.assertEqual(self.changes, [])

    def test_explicit_hidden_change_and_failed_hidden_fallback(self):
        self.attempt("miss", "LabSSID", "changed1")
        self.assertIn("hidden", self.calls)
        path = self.attempt("hidden_failure", "LabSSID", "changed1")
        self.assertEqual(path.read_text(), "[Security]\nPassphrase=changed1\n")
        self.assertEqual(self.calls[-2:], ["hidden", "connect"])

    def test_cancel_during_scan_preserves_the_saved_network(self):
        path = self.attempt("cancel", key="", status=143)
        self.assertEqual(self.changes, [])
        self.assertEqual(path.read_text(), saved)

    def test_credential_change_requires_fresh_association(self):
        names = []
        for key in ("changed1", "changed2", ""):
            with self.subTest(key=key):
                path = self.attempt("joined", "LabSSID", key)
                target = path if key else path.with_suffix(".open")
                self.assertEqual(target.stat().st_mode & 0o777, 0o600)
                self.assertEqual(target.read_text(), "[Security]\n" + ("Passphrase="+key+"\n" if key else ""))
                self.assertIn((target.name, "MOVED_TO"), self.changes)
                self.assertEqual(self.calls[-2:], ["disconnect", "connect"])
                names.extend(self.temps)
        self.assertEqual(len(set(names)), 3)

    def test_failed_publication_stops_before_disconnect(self):
        path = self.attempt("rename_error", "LabSSID", "changed1", status=1)
        self.assertEqual(path.read_text(), saved)
        self.assertEqual(list(path.parent.iterdir()), [path])
        self.assertNotIn("disconnect", self.calls)
        self.assertNotIn("connect", self.calls)


unittest.main()
PY
