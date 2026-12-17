# SPDX-License-Identifier: GPL-3.0-only
"""Headless RAOfflineProxy adapter for a single ArcherOS Casual account."""
import hashlib
import hmac
import json
import sqlite3
import threading
import time
from urllib.parse import parse_qsl, urlencode

import pilot
from raofflineproxy import cache_keys, flusher, rate_limit
from raofflineproxy.config import CONFIG_DIR
from raofflineproxy.proxy_service import ProxyRuntimeServer, error_json, ok_json
from raofflineproxy.rom_cache import build_achievement_game_ids
from raofflineproxy.storage import Storage

OPTIONS = dict(proxy_host="127.0.0.1", proxy_port=47861, cache_images=False)
ACTIONS = {"login2", "gameid", "achievementsets", "startsession",
           "unlocks", "ping", "awardachievement"}


class AccountStorage(Storage):
    def __init__(self, account):
        self.account = account
        if CONFIG_DIR != pilot.directory(account[0]):
            raise ValueError("account changed")
        super().__init__()
        self.rejected = self.is_token_invalid(account[1])
        self.state_path = CONFIG_DIR / "status.json"
        self.state = pilot.read(self.state_path)

    def update(self, **changes):
        with self._lock:
            self.state.update(changes)
            pilot.write(self.state_path, self.state)

    def load_login_credentials(self):
        if not self.rejected and self.account == pilot.account():
            return dict(user=self.account[0], token=self.account[1])

    def upsert_cache(self, cache_key, response_body, *args, **kwargs):
        if cache_key.startswith(cache_keys.PREFIX_LOGIN):
            login = json.loads(response_body)
            if login["User"].lower() != self.account[0].lower():
                raise ValueError("wrong user")
            login.pop("Token", None)
            response_body = json.dumps(login)
        if self.account[1] in response_body:
            raise ValueError("private response")
        super().upsert_cache(cache_key, response_body, *args, **kwargs)

    def mark_token_invalid(self, token):
        self.rejected = True
        super().mark_token_invalid(hashlib.sha256(token.encode()).hexdigest())
        self.update(error="auth")

    def is_token_invalid(self, token):
        return super().is_token_invalid(hashlib.sha256(token.encode()).hexdigest())


class Server(ProxyRuntimeServer):
    def __init__(self, db, nonce):
        super().__init__(OPTIONS, db)
        self.nonce = nonce
        self.game = 0
        self.ids = set()
        self.session = False
        self.requests = threading.Lock()

    def pending(self):
        return self.storage.pending_awards_exist_by_status("pending")

    def queue_award(self, path, raw_body, headers):
        # Sign exactly what is persisted. Upstream reattaches the current
        # account token in RAM when flushing, including after a fresh login.
        fields = dict(parse_qsl(raw_body))
        del fields["t"]
        return super().queue_award(path, urlencode(fields), headers)

    def process_proxy_request(self, method, path, raw_body, headers):
        if method != "POST" or path != "/dorequest.php":
            return error_json(403, "unsupported")
        with self.requests:
            try:
                return self.handle_form(raw_body, headers)
            except (ValueError, TypeError, KeyError):
                return error_json(400, "bad request")
            except (OSError, sqlite3.Error):
                return error_json(503, "storage unavailable")

    def handle_form(self, body, headers):
        pairs = parse_qsl(body, keep_blank_values=True, strict_parsing=True, max_num_fields=32)
        fields = dict(pairs)
        action = fields.get("r")
        credentials = self.storage.load_login_credentials()
        if (not credentials or len(pairs) != len(fields) or action not in ACTIONS
                or fields.get("h", "0") != "0" or "p" in fields):
            return error_json(403, "casual only")
        if action == "gameid":
            if set(fields) != {"r", "m"}:
                return error_json(403, "bad game request")
        else:
            if (fields.get("u", "").lower() != credentials["user"].lower()
                    or not hmac.compare_digest(fields.get("t", ""), self.nonce)):
                return error_json(403, "invalid session")
            fields["t"] = credentials["token"]
        if action in ("gameid", "achievementsets"):
            self.game, self.ids, self.session = 0, set(), False
            self.storage.update(game="", ready=False)
        if action == "startsession" and (not self.game or int(fields["g"]) != self.game):
            return error_json(403, "game not ready")
        if action == "awardachievement" and (not self.session or fields.get("h") != "0"
                                             or int(fields["a"]) not in self.ids):
            return error_json(403, "not in active set")
        agent = headers.get("User-Agent") or headers.get("user-agent", "")
        if not agent.startswith("RetroArch/"):
            return error_json(403, "RetroArch only")
        response = super().process_proxy_request(
            "POST", "/dorequest.php", urlencode(fields), {"User-Agent": agent})
        head, _, data = response.partition(b"\r\n\r\n")
        if head.startswith((b"HTTP/1.1 401 ", b"HTTP/1.1 403 ")):
            self.storage.mark_token_invalid(credentials["token"])
            return error_json(403, "login required")
        result = json.loads(data)
        if not result.get("Success"):
            if result.get("Code") in ("invalid_credentials", "expired_token", "invalid_token"):
                self.storage.mark_token_invalid(credentials["token"])
            return error_json(503, "request unavailable")
        if action == "login2":
            if result["User"].lower() != credentials["user"].lower():
                return error_json(403, "wrong user")
            result["Token"] = self.nonce
            return ok_json(json.dumps(result))
        if action == "achievementsets":
            self.game = int(result["GameId"])
            self.ids = set(build_achievement_game_ids([], [{"responseBody": data}]))
            self.storage.update(game=result["Title"][:128])
        if action == "startsession":
            user = credentials["user"]
            self.session = bool(self.ids and self.storage.get_cache(cache_keys.login(user))
                                and self.storage.get_cache(cache_keys.start_session(self.game, user)))
            self.storage.update(ready=self.session)
            if not self.session:
                return error_json(503, "open game online first")
        return response

    def sync(self):
        db = self.storage
        if not self.pending() or not db.load_login_credentials():
            return False
        now = time.time()
        if now < 1767225600 or any(item["queuedAt"] > now * 1000 for item in db.get_pending_awards()):
            db.update(error="clock")
            return False
        if rate_limit.paused_until() is not None:
            db.update(error="retry")
            return False
        if not self.refresh_reachability(force_probe=True):
            db.update(error="network")
            return False
        try:
            with self.pending_award_lock, rate_limit.background():
                outcome = flusher.flush_pending_awards(db, self.config_data)
        except (OSError, rate_limit.RateLimitedError):
            db.update(error="network")
            return False
        error = ""
        if db.rejected:
            error = "auth"
        elif outcome.skipped_stale:
            error = "stale"
        elif outcome.last_error or outcome.pending_remaining:
            error = "retry"
        if outcome.flushed:
            db.update(last_sync=int(time.time()), error=error)
        else:
            db.update(error=error)
        return not error
