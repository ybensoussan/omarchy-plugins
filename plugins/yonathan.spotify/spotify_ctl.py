#!/usr/bin/env python3
"""Lightweight zero-dependency Spotify Web API & librespot helper for Quickshell."""

from __future__ import annotations

import base64
import hashlib
import http.server
import json
import os
import re
import secrets
import shutil
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

APP_NAME = "yonathan-spotify"
CONFIG_DIR = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / APP_NAME
STATE_DIR = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local" / "state")) / APP_NAME
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / APP_NAME
ART_DIR = CACHE_DIR / "art"
SOLOIST_DATA = STATE_DIR / "soloist"
CAST_VENV_PYTHON = Path.home() / ".local" / "share" / APP_NAME / "venv" / "bin" / "python"
CAST_WAKE_SCRIPT = Path(__file__).resolve().parent / "cast_wake.py"

CONFIG_FILE = CONFIG_DIR / "config.json"
TOKEN_FILE = STATE_DIR / "tokens.json"
CAST_TOKEN_FILE = STATE_DIR / "cast_tokens.json"
RATE_LIMIT_FILE = STATE_DIR / "rate_limit.json"

# Public ncspot PKCE client ID (no client secret, no Spotify Dev App needed).
# Users may also configure their own Spotify Developer App client_id in config.json.
SHARED_CLIENT_ID = "d420a117a32841c2b3474932e49fb54b"
SHARED_REDIRECT_URI = "http://127.0.0.1:8989/ncspot_login"
CUSTOM_DEFAULT_REDIRECT_URI = "http://127.0.0.1:8989/login"

# Spotify's official Desktop PKCE client ID — used exclusively for spclient
# Cast device-auth token exchange (never sent to api.spotify.com).
DESKTOP_CLIENT_ID = "65b708073fc0480ea92a077233ca87bd"
DESKTOP_REDIRECT_URI = "http://127.0.0.1:8898/login"
DESKTOP_SCOPES = "streaming user-read-playback-state user-modify-playback-state"

AUTH_URL = "https://accounts.spotify.com/authorize"
TOKEN_URL = "https://accounts.spotify.com/api/token"
API_BASE = "https://api.spotify.com/v1"

SCOPES = " ".join([
    "streaming",
    "user-read-playback-state",
    "user-modify-playback-state",
    "user-read-currently-playing",
    "playlist-read-private",
    "playlist-read-collaborative",
    "user-library-read",
    "user-read-private",
])

ALLOWED_ART_HOSTS = (
    "i.scdn.co",
    "mosaic.scdn.co",
    "image-cdn-ak.spotifycdn.com",
    "image-cdn-fa.spotifycdn.com",
    "seeded-session-images.scdn.co",
    "lineup-images.scdn.co",
    "wrapped-images.spotifycdn.com",
    "thisis-images.spotifycdn.com",
    "newjams-images.scdn.co",
    "dailymix-images.scdn.co",
)
MAX_ART_BYTES = 5 * 1024 * 1024
HTTP_TIMEOUT = 10


def emit(payload: dict, exit_code: int = 0) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.exit(exit_code)


def ensure_dirs() -> None:
    for d in (CONFIG_DIR, STATE_DIR, CACHE_DIR, ART_DIR):
        d.mkdir(parents=True, exist_ok=True)


def load_json(path: Path) -> dict:
    try:
        if path.exists():
            data = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                return data
    except Exception:
        pass
    return {}


def save_json_atomic(path: Path, data: dict, mode: int = 0o600) -> None:
    ensure_dirs()
    tmp = path.with_suffix(".tmp")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, indent=2)
    except Exception:
        try:
            tmp.unlink()
        except OSError:
            pass
        raise
    os.replace(tmp, path)
    os.chmod(path, mode)


def get_client_config() -> tuple[str, str, bool]:
    cfg = load_json(CONFIG_FILE)
    custom_id = str(cfg.get("client_id") or "").strip()
    if re.fullmatch(r"[0-9a-fA-F]{32}", custom_id):
        redirect_uri = str(cfg.get("redirect_uri") or CUSTOM_DEFAULT_REDIRECT_URI).strip()
        return custom_id, redirect_uri, True
    return SHARED_CLIENT_ID, SHARED_REDIRECT_URI, False


def check_rate_limit() -> int:
    rl = load_json(RATE_LIMIT_FILE)
    until = float(rl.get("until", 0))
    now = time.time()
    if until > now:
        return int(until - now) + 1
    return 0


def set_rate_limit(retry_after: int) -> None:
    seconds = max(1, min(int(retry_after), 120))
    save_json_atomic(RATE_LIMIT_FILE, {"until": time.time() + seconds})


def clear_rate_limit() -> None:
    try:
        RATE_LIMIT_FILE.unlink()
    except OSError:
        pass


def open_browser(url: str) -> None:
    for cmd in ("omarchy-launch-browser", "xdg-open"):
        if shutil.which(cmd):
            subprocess.Popen(
                [cmd, url],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            return


def soloist_has_key() -> bool:
    if not SOLOIST_DATA.exists():
        return False
    if (SOLOIST_DATA / ".key_configured").exists():
        return True
    for p in SOLOIST_DATA.iterdir():
        if "key" in p.name.lower() and p.is_file() and p.stat().st_size > 0:
            return True
    return False


def daemon_status() -> dict:
    installed = shutil.which("soloist") is not None
    unit_exists = (Path.home() / ".config" / "systemd" / "user" / "soloist.service").exists()
    active = False
    if installed:
        try:
            proc = subprocess.run(
                ["systemctl", "--user", "is-active", "soloist.service"],
                capture_output=True,
                text=True,
                timeout=3,
            )
            active = proc.returncode == 0 and proc.stdout.strip() == "active"
        except Exception:
            active = False
    return {
        "installed": installed,
        "unitExists": unit_exists,
        "running": active,
        "authenticated": soloist_has_key() or active,
        "deviceName": socket.gethostname(),
    }


def cache_art(url: str) -> str:
    if not url:
        return ""
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "https" or not parsed.hostname:
        return ""
    host = parsed.hostname.lower()
    if not (host in ALLOWED_ART_HOSTS or host.endswith(".scdn.co") or host.endswith(".spotifycdn.com")):
        return ""
    ensure_dirs()
    digest = hashlib.sha256(url.encode("utf-8")).hexdigest()[:24]
    dest = ART_DIR / f"{digest}.jpg"
    if dest.exists() and dest.stat().st_size > 0:
        return "file://" + str(dest)
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "yonathan-spotify/1.0"})
        with urllib.request.urlopen(req, timeout=6) as resp:
            data = resp.read(MAX_ART_BYTES + 1)
            if len(data) == 0 or len(data) > MAX_ART_BYTES:
                return ""
        tmp = dest.with_suffix(".tmp")
        tmp.write_bytes(data)
        os.replace(tmp, dest)
        # Keep art cache bounded to ~150 images
        try:
            files = sorted(ART_DIR.glob("*.jpg"), key=lambda p: p.stat().st_mtime, reverse=True)
            for old in files[150:]:
                old.unlink(missing_ok=True)
        except Exception:
            pass
        return "file://" + str(dest)
    except Exception:
        return ""


def token_exchange(data: dict) -> dict:
    body = urllib.parse.urlencode(data).encode("utf-8")
    req = urllib.request.Request(
        TOKEN_URL,
        data=body,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT) as resp:
        return json.loads(resp.read().decode("utf-8"))


def get_valid_token() -> str | None:
    tokens = load_json(TOKEN_FILE)
    access_token = tokens.get("access_token")
    refresh_token = tokens.get("refresh_token")
    expires_at = float(tokens.get("expires_at", 0))
    client_id, _, _ = get_client_config()
    token_client_id = str(tokens.get("client_id") or client_id)

    if not access_token and not refresh_token:
        return None
    if access_token and time.time() < expires_at - 60 and token_client_id == client_id:
        return str(access_token)
    if not refresh_token:
        return None

    try:
        refreshed = token_exchange({
            "grant_type": "refresh_token",
            "refresh_token": refresh_token,
            "client_id": token_client_id,
        })
        new_access = refreshed.get("access_token")
        if not new_access:
            return None
        tokens["access_token"] = new_access
        if refreshed.get("refresh_token"):
            tokens["refresh_token"] = refreshed["refresh_token"]
        tokens["expires_at"] = time.time() + int(refreshed.get("expires_in", 3600))
        tokens["client_id"] = token_client_id
        save_json_atomic(TOKEN_FILE, tokens)
        return str(new_access)
    except Exception:
        return None


def api_request(
    method: str,
    path: str,
    params: dict | None = None,
    json_body: dict | None = None,
) -> tuple[int, dict | None, str]:
    wait_sec = check_rate_limit()
    if wait_sec > 0:
        return 429, None, f"Rate limited ({wait_sec}s)"

    token = get_valid_token()
    if not token:
        return 401, None, "Not authenticated"

    url = API_BASE + path
    if params:
        url += "?" + urllib.parse.urlencode(params)

    headers = {
        "Authorization": f"Bearer {token}",
        "Accept": "application/json",
    }
    data = None
    if json_body is not None:
        data = json.dumps(json_body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    elif method in ("POST", "PUT") and data is None:
        data = b""

    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT) as resp:
            status = resp.status
            raw = resp.read()
            clear_rate_limit()
            if not raw:
                return status, {}, ""
            try:
                return status, json.loads(raw.decode("utf-8")), ""
            except Exception:
                return status, {}, ""
    except urllib.error.HTTPError as err:
        raw = err.read().decode("utf-8", errors="replace")
        if err.code == 429:
            retry_after = err.headers.get("Retry-After", "5")
            try:
                ra = int(float(retry_after))
            except Exception:
                ra = 5
            set_rate_limit(ra)
            return 429, {"retryAfter": ra}, f"Rate limited ({ra}s)"
        msg = f"HTTP {err.code}"
        try:
            parsed = json.loads(raw)
            err_obj = parsed.get("error")
            if isinstance(err_obj, dict) and err_obj.get("message"):
                msg = str(err_obj["message"])
        except Exception:
            pass
        return err.code, None, msg
    except Exception as exc:
        return 0, None, str(exc)


def pick_image(images: list | None, prefer_small: bool = False) -> str:
    if not isinstance(images, list) or not images:
        return ""
    valid = [img for img in images if isinstance(img, dict) and img.get("url")]
    if not valid:
        return ""
    if prefer_small:
        valid.sort(key=lambda i: int(i.get("width") or 9999))
        for img in valid:
            if int(img.get("width") or 0) >= 64:
                return str(img["url"])
        return str(valid[0]["url"])
    # Medium (~300px) is crisp for 64-128px album art and tiny to download
    for img in valid:
        w = int(img.get("width") or 0)
        if 200 <= w <= 400:
            return str(img["url"])
    return str(valid[0]["url"])


def is_allowed_art_url(url: str) -> bool:
    if not url:
        return False
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "https" or not parsed.hostname:
        return False
    host = parsed.hostname.lower()
    return host in ALLOWED_ART_HOSTS or host.endswith(".scdn.co") or host.endswith(".spotifycdn.com")


def safe_art_url(images: list | None, prefer_small: bool = True) -> str:
    url = pick_image(images, prefer_small=prefer_small)
    return url if is_allowed_art_url(url) else ""


def simplify_track(item: dict, include_art: bool = True) -> dict:
    artists = ", ".join(str(a.get("name", "")) for a in (item.get("artists") or []) if a.get("name"))
    album = item.get("album") or {}
    art_url = safe_art_url(album.get("images"), prefer_small=True) if include_art else ""
    return {
        "kind": "track",
        "id": str(item.get("id") or ""),
        "uri": str(item.get("uri") or ""),
        "name": str(item.get("name") or ""),
        "artist": artists,
        "album": str(album.get("name") or ""),
        "durationMs": int(item.get("duration_ms") or 0),
        "artUrl": art_url,
    }


def cmd_auth() -> None:
    client_id, redirect_uri, is_custom = get_client_config()
    parsed = urllib.parse.urlparse(redirect_uri)
    host = parsed.hostname or "127.0.0.1"
    port = parsed.port or 8989
    expected_path = parsed.path or "/login"

    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(
        hashlib.sha256(verifier.encode("ascii")).digest()
    ).rstrip(b"=").decode("ascii")
    state = secrets.token_urlsafe(24)

    result: dict = {"code": None, "error": None}

    class CallbackHandler(http.server.BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            return

        def do_GET(self):
            req_parsed = urllib.parse.urlparse(self.path)
            if req_parsed.path != expected_path:
                self.send_response(404)
                self.end_headers()
                return
            qs = urllib.parse.parse_qs(req_parsed.query)
            if "error" in qs:
                result["error"] = qs["error"][0]
            elif qs.get("state", [""])[0] != state:
                result["error"] = "State mismatch"
            elif "code" in qs:
                result["code"] = qs["code"][0]
            else:
                result["error"] = "Missing authorization code"

            ok = result["code"] is not None
            html = (
                "<!doctype html><html><body style='font-family:monospace;background:#111;color:#eee;"
                "display:flex;align-items:center;justify-content:center;height:100vh;margin:0'>"
                f"<div><h2>{'Spotify connected' if ok else 'Spotify login failed'}</h2>"
                "<p>You can close this tab and return to Quickshell.</p></div></body></html>"
            ).encode("utf-8")
            self.send_response(200 if ok else 400)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(html)))
            self.end_headers()
            self.wfile.write(html)

    class ReusableServer(http.server.HTTPServer):
        allow_reuse_address = True

    try:
        server = ReusableServer((host, port), CallbackHandler)
    except OSError as exc:
        emit({"ok": False, "error": f"Could not listen on {host}:{port}: {exc}"}, 1)

    server.timeout = 180
    params = {
        "client_id": client_id,
        "response_type": "code",
        "redirect_uri": redirect_uri,
        "code_challenge_method": "S256",
        "code_challenge": challenge,
        "state": state,
        "scope": SCOPES,
    }
    url = AUTH_URL + "?" + urllib.parse.urlencode(params)
    open_browser(url)

    deadline = time.time() + 180
    while result["code"] is None and result["error"] is None and time.time() < deadline:
        server.handle_request()
    server.server_close()

    if result["error"]:
        emit({"ok": False, "error": str(result["error"])}, 1)
    if not result["code"]:
        emit({"ok": False, "error": "Login timed out"}, 1)

    try:
        tok = token_exchange({
            "grant_type": "authorization_code",
            "code": result["code"],
            "redirect_uri": redirect_uri,
            "client_id": client_id,
            "code_verifier": verifier,
        })
    except urllib.error.HTTPError as err:
        raw = err.read().decode("utf-8", errors="replace")
        emit({"ok": False, "error": f"Token exchange failed ({err.code}): {raw[:160]}"}, 1)
    except Exception as exc:
        emit({"ok": False, "error": f"Token exchange failed: {exc}"}, 1)

    if not tok.get("access_token"):
        emit({"ok": False, "error": "No access token returned"}, 1)

    save_json_atomic(TOKEN_FILE, {
        "access_token": tok["access_token"],
        "refresh_token": tok.get("refresh_token", ""),
        "expires_at": time.time() + int(tok.get("expires_in", 3600)),
        "client_id": client_id,
        "is_custom_client": is_custom,
    })
    clear_rate_limit()
    emit({"ok": True, "authenticated": True})


def cmd_status() -> None:
    daemon = daemon_status()
    client_id, _, is_custom = get_client_config()
    tokens = load_json(TOKEN_FILE)
    authenticated = bool(tokens.get("access_token") or tokens.get("refresh_token"))
    base = {
        "ok": True,
        "authenticated": authenticated,
        "customClientId": client_id if is_custom else "",
        "daemon": daemon,
        "rateLimitedSec": check_rate_limit(),
        "playing": False,
        "hasTrack": False,
        "track": None,
        "device": None,
        "progressMs": 0,
        "durationMs": 0,
        "repeatState": "off",
        "shuffleState": False,
        "volumePercent": 100,
    }
    if not authenticated:
        emit(base)

    code, data, err = api_request("GET", "/me/player")
    if code == 204:
        emit(base)
    if code == 401:
        base["authenticated"] = False
        base["error"] = "Session expired — please sign in again"
        emit(base)
    if code == 429:
        base["rateLimitedSec"] = int((data or {}).get("retryAfter", check_rate_limit()))
        base["error"] = err
        emit(base)
    if code != 200 or not isinstance(data, dict):
        base["error"] = err or f"Status failed ({code})"
        emit(base)

    item = data.get("item")
    device = data.get("device") or {}
    base["playing"] = bool(data.get("is_playing"))
    base["progressMs"] = int(data.get("progress_ms") or 0)
    base["repeatState"] = str(data.get("repeat_state") or "off")
    base["shuffleState"] = bool(data.get("shuffle_state"))
    if device.get("id") or device.get("name"):
        base["device"] = {
            "id": str(device.get("id") or ""),
            "name": str(device.get("name") or ""),
            "type": str(device.get("type") or ""),
            "isActive": bool(device.get("is_active")),
            "volumePercent": int(device.get("volume_percent") if device.get("volume_percent") is not None else 100),
        }
        base["volumePercent"] = base["device"]["volumePercent"]

    if isinstance(item, dict) and item.get("name"):
        artists = ", ".join(str(a.get("name", "")) for a in (item.get("artists") or []) if a.get("name"))
        album = item.get("album") or {}
        art_url = pick_image(album.get("images"), prefer_small=False)
        base["hasTrack"] = True
        base["durationMs"] = int(item.get("duration_ms") or 0)
        base["track"] = {
            "id": str(item.get("id") or ""),
            "uri": str(item.get("uri") or ""),
            "name": str(item.get("name") or ""),
            "artist": artists,
            "album": str(album.get("name") or ""),
            "artPath": cache_art(art_url) if art_url else "",
        }
    emit(base)


def find_preferred_device_id() -> str | None:
    code, data, _ = api_request("GET", "/me/player/devices")
    if code != 200 or not isinstance(data, dict):
        return None
    devices = data.get("devices") or []
    for d in devices:
        if d.get("is_active") and d.get("id"):
            return str(d["id"])
    hostname = socket.gethostname().lower()
    for d in devices:
        if str(d.get("name") or "").lower() == hostname and d.get("id"):
            return str(d["id"])
    if devices and devices[0].get("id"):
        return str(devices[0]["id"])
    return None


def discover_cast_devices() -> list[dict]:
    if shutil.which("avahi-browse") is None:
        return []
    try:
        proc = subprocess.run(
            ["avahi-browse", "-r", "-t", "-p", "_googlecast._tcp"],
            capture_output=True,
            text=True,
            timeout=4,
        )
    except Exception:
        return []
    if proc.returncode != 0:
        return []

    found: dict[str, dict] = {}
    for line in proc.stdout.splitlines():
        if not line.startswith("="):
            continue
        parts = line.split(";")
        if len(parts) < 10:
            continue
        proto = parts[2]
        address = parts[7].strip()
        try:
            port = int(parts[8].strip())
        except Exception:
            continue
        txt_raw = ";".join(parts[9:])
        kv: dict[str, str] = {}
        for m in re.finditer(r'"([^"=]+)=([^"]*)"', txt_raw):
            kv[m.group(1)] = m.group(2)

        name = kv.get("fn", "").strip()
        cast_id = kv.get("id", "").strip()
        model = kv.get("md", "").strip()
        if not name or not address:
            continue

        # Prefer IPv4 entry if both IPv4 and IPv6 appear for the same Cast UUID
        key = cast_id or name.lower()
        if key in found and proto != "IPv4":
            continue

        model_low = model.lower()
        if "group" in model_low:
            dev_type = "CastGroup"
        elif "hub" in model_low or "tv" in model_low or "chromecast ultra" in model_low:
            dev_type = "CastVideo"
        else:
            dev_type = "CastAudio"

        found[key] = {
            "id": f"cast:{key}",
            "name": name,
            "type": dev_type,
            "isActive": False,
            "volumePercent": 100,
            "source": "cast",
            "castHost": address,
            "castPort": port,
            "castUuid": cast_id,
            "castModel": model,
        }
    return sorted(found.values(), key=lambda d: d["name"].lower())


def cmd_devices() -> None:
    code, data, err = api_request("GET", "/me/player/devices")
    devices = []
    seen_names: set[str] = set()
    if code == 200 and isinstance(data, dict):
        for d in (data.get("devices") or []):
            name = str(d.get("name") or "Unknown")
            seen_names.add(name.strip().lower())
            devices.append({
                "id": str(d.get("id") or ""),
                "name": name,
                "type": str(d.get("type") or ""),
                "isActive": bool(d.get("is_active")),
                "volumePercent": int(d.get("volume_percent") if d.get("volume_percent") is not None else 100),
                "source": "connect",
            })

    # Merge local Google Cast devices not currently active in Spotify Connect
    for c in discover_cast_devices():
        if c["name"].strip().lower() not in seen_names:
            devices.append(c)

    if code != 200 and not devices:
        emit({"ok": False, "error": err or f"Failed ({code})", "devices": [], "daemon": daemon_status()})
    emit({"ok": True, "devices": devices, "daemon": daemon_status()})


def get_valid_cast_token() -> str | None:
    tokens = load_json(CAST_TOKEN_FILE)
    access_token = tokens.get("access_token")
    refresh_token = tokens.get("refresh_token")
    expires_at = float(tokens.get("expires_at", 0))

    if not access_token and not refresh_token:
        return None
    if access_token and time.time() < expires_at - 60:
        return str(access_token)
    if not refresh_token:
        return None

    try:
        refreshed = token_exchange({
            "grant_type": "refresh_token",
            "refresh_token": refresh_token,
            "client_id": DESKTOP_CLIENT_ID,
        })
        new_access = refreshed.get("access_token")
        if not new_access:
            return None
        tokens["access_token"] = new_access
        if refreshed.get("refresh_token"):
            tokens["refresh_token"] = refreshed["refresh_token"]
        tokens["expires_at"] = time.time() + int(refreshed.get("expires_in", 3600))
        save_json_atomic(CAST_TOKEN_FILE, tokens)
        return str(new_access)
    except Exception:
        return None


def run_pkce_flow(client_id: str, redirect_uri: str, scopes: str) -> tuple[dict | None, str]:
    parsed = urllib.parse.urlparse(redirect_uri)
    host = parsed.hostname or "127.0.0.1"
    port = parsed.port or 8989
    expected_path = parsed.path or "/login"

    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(
        hashlib.sha256(verifier.encode("ascii")).digest()
    ).rstrip(b"=").decode("ascii")
    state = secrets.token_urlsafe(24)

    result: dict = {"code": None, "error": None}

    class CallbackHandler(http.server.BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            return

        def do_GET(self):
            req_parsed = urllib.parse.urlparse(self.path)
            if req_parsed.path != expected_path:
                self.send_response(404)
                self.end_headers()
                return
            qs = urllib.parse.parse_qs(req_parsed.query)
            if "error" in qs:
                result["error"] = qs["error"][0]
            elif qs.get("state", [""])[0] != state:
                result["error"] = "State mismatch"
            elif "code" in qs:
                result["code"] = qs["code"][0]
            else:
                result["error"] = "Missing authorization code"

            ok = result["code"] is not None
            html = (
                "<!doctype html><html><body style='font-family:monospace;background:#111;color:#eee;"
                "display:flex;align-items:center;justify-content:center;height:100vh;margin:0'>"
                f"<div><h2>{'Spotify connected' if ok else 'Spotify login failed'}</h2>"
                "<p>You can close this tab and return to Quickshell.</p></div></body></html>"
            ).encode("utf-8")
            self.send_response(200 if ok else 400)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(html)))
            self.end_headers()
            self.wfile.write(html)

    class ReusableServer(http.server.HTTPServer):
        allow_reuse_address = True

    try:
        server = ReusableServer((host, port), CallbackHandler)
    except OSError as exc:
        return None, f"Could not listen on {host}:{port}: {exc}"

    server.timeout = 180
    params = {
        "client_id": client_id,
        "response_type": "code",
        "redirect_uri": redirect_uri,
        "code_challenge_method": "S256",
        "code_challenge": challenge,
        "state": state,
        "scope": scopes,
    }
    open_browser(AUTH_URL + "?" + urllib.parse.urlencode(params))

    deadline = time.time() + 180
    while result["code"] is None and result["error"] is None and time.time() < deadline:
        server.handle_request()
    server.server_close()

    if result["error"]:
        return None, str(result["error"])
    if not result["code"]:
        return None, "Login timed out"

    try:
        tok = token_exchange({
            "grant_type": "authorization_code",
            "code": result["code"],
            "redirect_uri": redirect_uri,
            "client_id": client_id,
            "code_verifier": verifier,
        })
    except urllib.error.HTTPError as err:
        raw = err.read().decode("utf-8", errors="replace")
        return None, f"Token exchange failed ({err.code}): {raw[:160]}"
    except Exception as exc:
        return None, f"Token exchange failed: {exc}"

    if not tok.get("access_token"):
        return None, "No access token returned"
    return tok, ""


def cmd_cast_auth() -> None:
    tok, err = run_pkce_flow(DESKTOP_CLIENT_ID, DESKTOP_REDIRECT_URI, DESKTOP_SCOPES)
    if err or not tok:
        emit({"ok": False, "error": err or "Cast auth failed"}, 1)
    save_json_atomic(CAST_TOKEN_FILE, {
        "access_token": tok["access_token"],
        "refresh_token": tok.get("refresh_token", ""),
        "expires_at": time.time() + int(tok.get("expires_in", 3600)),
        "client_id": DESKTOP_CLIENT_ID,
    })
    emit({"ok": True, "castAuthenticated": True})


def cmd_wake_cast(args: list[str]) -> None:
    if len(args) < 5:
        emit({"ok": False, "error": "Missing cast parameters"}, 1)
    host, port, cast_uuid, model, name = args[0], args[1], args[2], args[3], args[4]

    # First check if Spotify already sees it as an active Connect device
    code, data, _ = api_request("GET", "/me/player/devices")
    if code == 200 and isinstance(data, dict):
        for d in (data.get("devices") or []):
            if str(d.get("name") or "").strip().lower() == name.strip().lower() and d.get("id"):
                cmd_transfer(str(d["id"]))
                return

    if not CAST_VENV_PYTHON.exists() or not CAST_WAKE_SCRIPT.exists():
        emit({"ok": False, "error": "Cast wake helper not installed"}, 1)

    cast_token = get_valid_cast_token()
    if not cast_token:
        # Automatically run one-time Spotify Desktop PKCE login for Cast wake
        tok, err = run_pkce_flow(DESKTOP_CLIENT_ID, DESKTOP_REDIRECT_URI, DESKTOP_SCOPES)
        if err or not tok:
            emit({"ok": False, "error": f"Cast sign-in required: {err}"}, 1)
        save_json_atomic(CAST_TOKEN_FILE, {
            "access_token": tok["access_token"],
            "refresh_token": tok.get("refresh_token", ""),
            "expires_at": time.time() + int(tok.get("expires_in", 3600)),
            "client_id": DESKTOP_CLIENT_ID,
        })
        cast_token = str(tok["access_token"])

    try:
        proc = subprocess.run(
            [str(CAST_VENV_PYTHON), str(CAST_WAKE_SCRIPT), host, port, cast_uuid, model, name, cast_token],
            capture_output=True,
            text=True,
            timeout=35,
        )
    except Exception as exc:
        emit({"ok": False, "error": f"Wake cast failed: {exc}"}, 1)

    wake_res = {}
    try:
        wake_res = json.loads(proc.stdout.strip() or "{}")
    except Exception:
        pass

    if wake_res.get("ok") is False and wake_res.get("error"):
        emit({"ok": False, "error": str(wake_res["error"])}, 1)

    target_id = str(wake_res.get("deviceId") or "")
    # Poll Spotify Connect briefly for the woken Cast device to register
    for _ in range(6):
        code, data, _ = api_request("GET", "/me/player/devices")
        if code == 200 and isinstance(data, dict):
            for d in (data.get("devices") or []):
                did = str(d.get("id") or "")
                dname = str(d.get("name") or "").strip().lower()
                if did and ((target_id and did == target_id) or dname == name.strip().lower()):
                    cmd_transfer(did)
                    return
        time.sleep(0.8)

    emit({"ok": False, "error": f"Woke {name}, but Spotify Connect has not listed it yet — try again in a moment"}, 1)


def cmd_transfer(device_id: str) -> None:
    code, _, err = api_request("PUT", "/me/player", json_body={"device_ids": [device_id], "play": True})
    if code in (200, 202, 204):
        emit({"ok": True})
    emit({"ok": False, "error": err or f"Transfer failed ({code})"})


def cmd_control(action: str, args: list[str]) -> None:
    if action == "play":
        code, _, err = api_request("PUT", "/me/player/play")
        if code == 404:
            dev = find_preferred_device_id()
            if dev:
                code, _, err = api_request("PUT", "/me/player/play", params={"device_id": dev})
    elif action == "pause":
        code, _, err = api_request("PUT", "/me/player/pause")
    elif action == "next":
        code, _, err = api_request("POST", "/me/player/next")
    elif action == "prev":
        code, _, err = api_request("POST", "/me/player/previous")
    elif action == "repeat":
        state = args[0] if args else "off"
        if state not in ("off", "context", "track"):
            state = "off"
        code, _, err = api_request("PUT", "/me/player/repeat", params={"state": state})
    elif action == "shuffle":
        val = "true" if (args and args[0].lower() in ("1", "true", "on")) else "false"
        code, _, err = api_request("PUT", "/me/player/shuffle", params={"state": val})
    elif action == "seek":
        pos = max(0, int(args[0])) if args else 0
        code, _, err = api_request("PUT", "/me/player/seek", params={"position_ms": pos})
    elif action == "volume":
        vol = max(0, min(100, int(args[0]))) if args else 80
        code, _, err = api_request("PUT", "/me/player/volume", params={"volume_percent": vol})
    else:
        emit({"ok": False, "error": f"Unknown action: {action}"}, 1)

    if code in (200, 202, 204):
        emit({"ok": True})
    emit({"ok": False, "error": err or f"Action failed ({code})"})


def cmd_play_uri(args: list[str]) -> None:
    if not args:
        emit({"ok": False, "error": "Missing URI"}, 1)
    uri = args[0]
    context_uri = args[1] if len(args) > 1 and args[1] else ""
    body: dict
    if context_uri and not uri.startswith("spotify:episode:"):
        body = {"context_uri": context_uri, "offset": {"uri": uri}}
    elif uri.startswith("spotify:track:") or uri.startswith("spotify:episode:"):
        body = {"uris": [uri]}
    else:
        body = {"context_uri": uri}

    code, _, err = api_request("PUT", "/me/player/play", json_body=body)
    if code == 404:
        dev = find_preferred_device_id()
        if dev:
            code, _, err = api_request("PUT", "/me/player/play", params={"device_id": dev}, json_body=body)
    if code in (200, 202, 204):
        emit({"ok": True})
    emit({"ok": False, "error": err or f"Play failed ({code})"})


def cmd_search(query: str) -> None:
    q = query.strip()
    if not q:
        emit({"ok": True, "tracks": [], "albums": [], "playlists": []})
    code, data, err = api_request(
        "GET",
        "/search",
        params={"q": q, "type": "track,album,playlist", "limit": 10},
    )
    if code != 200 or not isinstance(data, dict):
        emit({"ok": False, "error": err or f"Search failed ({code})", "tracks": [], "albums": [], "playlists": []})

    tracks = [simplify_track(t) for t in ((data.get("tracks") or {}).get("items") or []) if isinstance(t, dict)]
    albums = []
    for a in ((data.get("albums") or {}).get("items") or []):
        if not isinstance(a, dict):
            continue
        artists = ", ".join(str(x.get("name", "")) for x in (a.get("artists") or []) if x.get("name"))
        albums.append({
            "kind": "album",
            "id": str(a.get("id") or ""),
            "uri": str(a.get("uri") or ""),
            "name": str(a.get("name") or ""),
            "artist": artists,
            "totalTracks": int(a.get("total_tracks") or 0),
            "artUrl": safe_art_url(a.get("images"), prefer_small=True),
        })
    playlists = []
    for p in ((data.get("playlists") or {}).get("items") or []):
        if not isinstance(p, dict):
            continue
        owner = str((p.get("owner") or {}).get("display_name") or "")
        playlists.append({
            "kind": "playlist",
            "id": str(p.get("id") or ""),
            "uri": str(p.get("uri") or ""),
            "name": str(p.get("name") or ""),
            "owner": owner,
            "totalTracks": int((p.get("tracks") or {}).get("total") or 0),
            "artUrl": safe_art_url(p.get("images"), prefer_small=True),
        })
    emit({"ok": True, "tracks": tracks, "albums": albums, "playlists": playlists})


def cmd_playlists() -> None:
    code, data, err = api_request("GET", "/me/playlists", params={"limit": 50})
    if code != 200 or not isinstance(data, dict):
        emit({"ok": False, "error": err or f"Playlists failed ({code})", "items": []})
    items = []
    for p in (data.get("items") or []):
        if not isinstance(p, dict):
            continue
        owner = str((p.get("owner") or {}).get("display_name") or "")
        items.append({
            "kind": "playlist",
            "id": str(p.get("id") or ""),
            "uri": str(p.get("uri") or ""),
            "name": str(p.get("name") or ""),
            "owner": owner,
            "totalTracks": int((p.get("tracks") or {}).get("total") or 0),
            "artUrl": safe_art_url(p.get("images"), prefer_small=True),
        })
    emit({"ok": True, "items": items})


def cmd_playlist_tracks(playlist_id: str) -> None:
    pid = urllib.parse.quote(playlist_id, safe="")
    code, data, err = api_request("GET", f"/playlists/{pid}/tracks", params={"limit": 50})
    if code != 200 or not isinstance(data, dict):
        emit({"ok": False, "error": err or f"Playlist tracks failed ({code})", "items": []})
    tracks = []
    for entry in (data.get("items") or []):
        if not isinstance(entry, dict):
            continue
        t = entry.get("track")
        if isinstance(t, dict) and t.get("uri"):
            tracks.append(simplify_track(t))
    emit({"ok": True, "items": tracks})


def cmd_albums() -> None:
    code, data, err = api_request("GET", "/me/albums", params={"limit": 50})
    if code != 200 or not isinstance(data, dict):
        emit({"ok": False, "error": err or f"Albums failed ({code})", "items": []})
    items = []
    for entry in (data.get("items") or []):
        if not isinstance(entry, dict):
            continue
        a = entry.get("album")
        if not isinstance(a, dict):
            continue
        artists = ", ".join(str(x.get("name", "")) for x in (a.get("artists") or []) if x.get("name"))
        items.append({
            "kind": "album",
            "id": str(a.get("id") or ""),
            "uri": str(a.get("uri") or ""),
            "name": str(a.get("name") or ""),
            "artist": artists,
            "totalTracks": int(a.get("total_tracks") or 0),
            "artUrl": safe_art_url(a.get("images"), prefer_small=True),
        })
    emit({"ok": True, "items": items})


def cmd_album_tracks(album_id: str) -> None:
    aid = urllib.parse.quote(album_id, safe="")
    code, data, err = api_request("GET", f"/albums/{aid}/tracks", params={"limit": 50})
    if code != 200 or not isinstance(data, dict):
        emit({"ok": False, "error": err or f"Album tracks failed ({code})", "items": []})
    tracks = []
    for t in (data.get("items") or []):
        if isinstance(t, dict) and t.get("uri"):
            tracks.append(simplify_track(t))
    emit({"ok": True, "items": tracks})


def cmd_songs() -> None:
    code, data, err = api_request("GET", "/me/tracks", params={"limit": 50})
    if code != 200 or not isinstance(data, dict):
        emit({"ok": False, "error": err or f"Saved songs failed ({code})", "items": []})
    tracks = []
    for entry in (data.get("items") or []):
        if not isinstance(entry, dict):
            continue
        t = entry.get("track")
        if isinstance(t, dict) and t.get("uri"):
            tracks.append(simplify_track(t))
    emit({"ok": True, "items": tracks})


def cmd_podcasts() -> None:
    code, data, err = api_request("GET", "/me/shows", params={"limit": 50})
    if code != 200 or not isinstance(data, dict):
        emit({"ok": False, "error": err or f"Podcasts failed ({code})", "items": []})
    items = []
    for entry in (data.get("items") or []):
        if not isinstance(entry, dict):
            continue
        s = entry.get("show")
        if not isinstance(s, dict):
            continue
        items.append({
            "kind": "show",
            "id": str(s.get("id") or ""),
            "uri": str(s.get("uri") or ""),
            "name": str(s.get("name") or ""),
            "publisher": str(s.get("publisher") or ""),
            "totalEpisodes": int(s.get("total_episodes") or 0),
            "artUrl": safe_art_url(s.get("images"), prefer_small=True),
        })
    emit({"ok": True, "items": items})


def cmd_podcast_episodes(show_id: str) -> None:
    sid = urllib.parse.quote(show_id, safe="")
    code, data, err = api_request("GET", f"/shows/{sid}/episodes", params={"limit": 50})
    if code != 200 or not isinstance(data, dict):
        emit({"ok": False, "error": err or f"Episodes failed ({code})", "items": []})
    items = []
    for ep in (data.get("items") or []):
        if not isinstance(ep, dict) or not ep.get("uri"):
            continue
        items.append({
            "kind": "episode",
            "id": str(ep.get("id") or ""),
            "uri": str(ep.get("uri") or ""),
            "name": str(ep.get("name") or ""),
            "artist": str(ep.get("release_date") or ""),
            "album": "",
            "durationMs": int(ep.get("duration_ms") or 0),
            "artUrl": safe_art_url(ep.get("images"), prefer_small=True),
        })
    emit({"ok": True, "items": items})


def cmd_set_client_id(value: str) -> None:
    cid = value.strip()
    cfg = load_json(CONFIG_FILE)
    if cid == "":
        cfg.pop("client_id", None)
        save_json_atomic(CONFIG_FILE, cfg)
        emit({"ok": True, "customClientId": ""})
    if not re.fullmatch(r"[0-9a-fA-F]{32}", cid):
        emit({"ok": False, "error": "Client ID must be 32 hexadecimal characters"}, 1)
    cfg["client_id"] = cid
    save_json_atomic(CONFIG_FILE, cfg)
    emit({"ok": True, "customClientId": cid})


def cmd_logout() -> None:
    try:
        TOKEN_FILE.unlink()
    except OSError:
        pass
    clear_rate_limit()
    emit({"ok": True, "authenticated": False})


def cmd_set_soloist_key(key: str) -> None:
    if shutil.which("soloist") is None:
        emit({"ok": False, "error": "soloist is not installed", "daemon": daemon_status()}, 1)
    cleaned = key.strip()
    if not cleaned:
        emit({"ok": False, "error": "API key cannot be empty", "daemon": daemon_status()}, 1)
    SOLOIST_DATA.mkdir(parents=True, exist_ok=True)
    try:
        proc = subprocess.run(
            ["soloist", "setup-api-key", "--data-dir", str(SOLOIST_DATA)],
            input=cleaned + "\n",
            capture_output=True,
            text=True,
            timeout=10,
        )
        if proc.returncode != 0:
            msg = (proc.stderr or proc.stdout or "Failed to save Soloist key").strip()
            emit({"ok": False, "error": msg[:160], "daemon": daemon_status()}, 1)
        (SOLOIST_DATA / ".key_configured").write_text("1\n", encoding="utf-8")
        os.chmod(SOLOIST_DATA / ".key_configured", 0o600)
        subprocess.run(["systemctl", "--user", "daemon-reload"], capture_output=True, timeout=5)
        subprocess.run(["systemctl", "--user", "enable", "--now", "soloist.service"], capture_output=True, timeout=10)
        subprocess.run(["systemctl", "--user", "restart", "soloist.service"], capture_output=True, timeout=10)
        time.sleep(0.8)
        emit({"ok": True, "daemon": daemon_status()})
    except Exception as exc:
        emit({"ok": False, "error": str(exc)[:160], "daemon": daemon_status()}, 1)


def cmd_daemon_action(action: str) -> None:
    if action not in ("start", "restart", "stop"):
        emit({"ok": False, "error": "Invalid daemon action"}, 1)
    try:
        if action in ("start", "restart"):
            subprocess.run(["systemctl", "--user", "reset-failed", "soloist.service"], capture_output=True, timeout=5)
        subprocess.run(
            ["systemctl", "--user", action, "soloist.service"],
            capture_output=True,
            text=True,
            timeout=10,
            check=True,
        )
        emit({"ok": True, "daemon": daemon_status()})
    except subprocess.CalledProcessError as err:
        msg = (err.stderr or err.stdout or str(err)).strip()
        emit({"ok": False, "error": msg[:160], "daemon": daemon_status()})
    except Exception as exc:
        emit({"ok": False, "error": str(exc), "daemon": daemon_status()})


def main() -> None:
    if len(sys.argv) < 2:
        emit({"ok": False, "error": "Missing command"}, 1)
    cmd = sys.argv[1]
    args = sys.argv[2:]

    if cmd == "auth":
        cmd_auth()
    elif cmd == "status":
        cmd_status()
    elif cmd == "devices":
        cmd_devices()
    elif cmd == "transfer" and args:
        cmd_transfer(args[0])
    elif cmd == "cast-auth":
        cmd_cast_auth()
    elif cmd == "wake-cast" and args:
        cmd_wake_cast(args)
    elif cmd in ("play", "pause", "next", "prev", "repeat", "shuffle", "seek", "volume"):
        cmd_control(cmd, args)
    elif cmd == "play-uri":
        cmd_play_uri(args)
    elif cmd == "search":
        cmd_search(" ".join(args))
    elif cmd == "playlists":
        cmd_playlists()
    elif cmd == "playlist-tracks" and args:
        cmd_playlist_tracks(args[0])
    elif cmd == "albums":
        cmd_albums()
    elif cmd == "album-tracks" and args:
        cmd_album_tracks(args[0])
    elif cmd == "songs":
        cmd_songs()
    elif cmd == "podcasts":
        cmd_podcasts()
    elif cmd == "podcast-episodes" and args:
        cmd_podcast_episodes(args[0])
    elif cmd == "set-client-id":
        cmd_set_client_id(args[0] if args else "")
    elif cmd == "logout":
        cmd_logout()
    elif cmd == "set-soloist-key":
        cmd_set_soloist_key(args[0] if args else "")
    elif cmd == "daemon" and args:
        cmd_daemon_action(args[0])
    else:
        emit({"ok": False, "error": f"Unknown command: {cmd}"}, 1)


if __name__ == "__main__":
    main()
