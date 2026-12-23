#!/usr/bin/env python3
"""Wake an idle Google Cast device and launch the Spotify Cast receiver."""

from __future__ import annotations

import hashlib
import json
import sys
import threading
import urllib.error
import urllib.request
import uuid

import pychromecast
from pychromecast.controllers import BaseController

APP_SPOTIFY = "CC32E753"
APP_NAMESPACE = "urn:x-cast:com.spotify.chromecast.secure.v1"
DESKTOP_CLIENT_ID = "65b708073fc0480ea92a077233ca87bd"


def fetch_client_token(client_id: str) -> str:
    payload = json.dumps({
        "client_data": {
            "client_version": "1.2.50.335.g5e2860a8",
            "client_id": client_id,
            "js_sdk_data": {
                "device_brand": "unknown",
                "device_model": "desktop",
                "os": "linux",
                "os_version": "unknown",
            },
        }
    }).encode("utf-8")
    req = urllib.request.Request(
        "https://clienttoken.spotify.com/v1/clienttoken",
        data=payload,
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=6) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            return str((data.get("granted_token") or {}).get("token") or "")
    except Exception:
        return ""


def exchange_cast_token(access_token: str, cast_client_id: str, device_id: str) -> tuple[str, str]:
    """Exchange a Spotify Desktop access token for a Cast-receiver-scoped token."""
    if not cast_client_id or not device_id:
        return access_token, ""

    body = json.dumps({"clientId": cast_client_id, "deviceId": device_id}).encode("utf-8")
    client_tok = fetch_client_token(DESKTOP_CLIENT_ID)
    last_err = ""

    for host in ("gew4-spclient.spotify.com", "spclient.wg.spotify.com"):
        for use_ct in (True, False):
            headers = {
                "Authorization": f"Bearer {access_token}",
                "Content-Type": "application/json",
                "Accept": "application/json",
            }
            if use_ct and client_tok:
                headers["client-token"] = client_tok
            req = urllib.request.Request(
                f"https://{host}/device-auth/v1/refresh",
                data=body,
                headers=headers,
                method="POST",
            )
            try:
                with urllib.request.urlopen(req, timeout=6) as resp:
                    data = json.loads(resp.read().decode("utf-8"))
                    exchanged = str(data.get("accessToken") or "")
                    if exchanged:
                        return exchanged, ""
            except urllib.error.HTTPError as err:
                raw = err.read().decode("utf-8", errors="replace")[:160]
                last_err = f"spclient {err.code}: {raw}"
            except Exception as exc:
                last_err = str(exc)[:160]
    return access_token, last_err


class SpotifyCastController(BaseController):
    def __init__(self, access_token: str, remote_name: str, is_group: bool):
        super().__init__(APP_NAMESPACE, APP_SPOTIFY)
        self.access_token = access_token
        self.remote_name = remote_name
        self.device_id = hashlib.md5(remote_name.encode("utf-8")).hexdigest()
        self.is_group = is_group
        self.error: str | None = None
        self.exchange_err: str = ""
        self.last_status_str: str = ""
        self.logged_in = False
        self.done = threading.Event()

    def receive_message(self, _message, data: dict) -> bool:
        msg_type = data.get("type")
        payload = data.get("payload") or {}
        if msg_type == "getInfoResponse":
            returned_id = str(payload.get("deviceID") or payload.get("deviceId") or "")
            if returned_id:
                self.device_id = returned_id
            cast_client_id = str(payload.get("clientID") or "")
            blob, ex_err = exchange_cast_token(self.access_token, cast_client_id, self.device_id)
            self.exchange_err = ex_err
            self.send_message({
                "type": "addUser",
                "payload": {
                    "blob": blob,
                    "tokenType": "accesstoken",
                },
            })
            return True
        if msg_type == "getInfoError":
            self.error = f"Cast getInfo failed: {payload.get('statusString') or payload}"
            self.done.set()
            return True
        if msg_type == "addUserResponse":
            returned_id = str(payload.get("deviceId") or payload.get("deviceID") or "")
            if returned_id:
                self.device_id = returned_id
            self.logged_in = True
            self.done.set()
            return True
        if msg_type == "addUserError":
            status_str = str(payload.get("statusString") or "ERROR-LOGIN-FAILED")
            self.last_status_str = status_str
            extra = f" ({self.exchange_err})" if self.exchange_err else ""
            self.error = f"Cast refused Spotify login ({status_str}){extra}"
            self.done.set()
            return True
        return False

    def wake(self, timeout: float = 14.0) -> tuple[bool, str, str | None]:
        def send_get_info():
            self.send_message({
                "type": "getInfo",
                "payload": {
                    "remoteName": self.remote_name,
                    "deviceID": self.device_id,
                    "deviceAPI_isGroup": self.is_group,
                },
            })

        def on_launch(_ok, _resp):
            send_get_info()

        self.error = None
        self.last_status_str = ""
        self.logged_in = False
        self.done.clear()
        self.launch(callback_function=on_launch)
        self.done.wait(timeout)

        # Right after an earlier sign-in or when switching Cast devices/groups,
        # the Spotify receiver can answer 409 ERROR-CANNOT-LOAD on the first
        # addUser; one retry after a brief pause normally succeeds.
        if not self.logged_in and self.last_status_str == "ERROR-CANNOT-LOAD":
            import time
            time.sleep(1.5)
            self.error = None
            self.last_status_str = ""
            self.done.clear()
            send_get_info()
            self.done.wait(timeout)

        return self.logged_in, self.device_id, self.error


def main() -> None:
    if len(sys.argv) < 7:
        print(json.dumps({"ok": False, "error": "Missing arguments"}))
        sys.exit(1)

    host = sys.argv[1]
    port = int(sys.argv[2])
    raw_uuid = sys.argv[3]
    model = sys.argv[4] or "Chromecast"
    name = sys.argv[5] or "Cast"
    access_token = sys.argv[6]

    try:
        cast_uuid = uuid.UUID(raw_uuid) if len(raw_uuid) >= 32 else uuid.uuid5(uuid.NAMESPACE_DNS, f"{host}:{port}")
    except Exception:
        cast_uuid = uuid.uuid5(uuid.NAMESPACE_DNS, f"{host}:{port}")

    is_group = "group" in model.lower()
    cast = None
    try:
        cast = pychromecast.get_chromecast_from_host(
            (host, port, cast_uuid, model, name),
            tries=2,
            retry_wait=1.0,
            timeout=6.0,
        )
        cast.wait(timeout=6.0)
        ctrl = SpotifyCastController(access_token, name, is_group)
        cast.register_handler(ctrl)
        ok, device_id, err = ctrl.wake(timeout=14.0)
        if err:
            print(json.dumps({"ok": False, "error": err}))
            sys.exit(1)
        if not ok:
            print(json.dumps({"ok": False, "error": f"Timed out waiting for {name} to join Spotify Connect"}))
            sys.exit(1)
        print(json.dumps({"ok": True, "deviceId": device_id}))
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)[:180]}))
        sys.exit(1)
    finally:
        if cast is not None:
            try:
                cast.disconnect(timeout=2.0)
            except Exception:
                pass


if __name__ == "__main__":
    main()
