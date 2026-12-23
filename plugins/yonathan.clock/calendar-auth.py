#!/usr/bin/env python3
"""One-time interactive sign-in for Microsoft Graph calendar sources.

Run this from a terminal (not from the shell plugin) for each "graph"-type
source in ~/.config/omarchy/calendar-sources.json. It walks you through the
device-code flow: visit a URL, enter a code, sign in. The resulting refresh
token is stored in the system keyring via secret-tool, not as a plain file.

Re-run it if calendar-fetch.py reports "run calendar-auth.py again" (the
refresh token expired or was revoked).
"""
import json
import os
import subprocess
import sys

import msal

CONFIG_PATH = os.path.expanduser("~/.config/omarchy/calendar-sources.json")
GRAPH_SCOPES = ["Calendars.Read"]
GRAPH_SECRET_SERVICE = "omarchy-calendar"


def trim_cache_blob(blob):
    """Keep only what acquire_token_silent needs to refresh from scratch:
    the refresh token, account, and app metadata entries. Graph's access
    and ID tokens are JWTs that alone can exceed gnome-keyring's 8192-byte
    secret size limit, and they are not needed — MSAL fetches a fresh
    access token from the refresh token whenever it is not already cached.
    """
    try:
        data = json.loads(blob)
    except Exception:
        return blob
    for key in ("AccessToken", "IdToken"):
        data.pop(key, None)
    return json.dumps(data)


def secret_store(account, blob):
    subprocess.run(
        ["secret-tool", "store", "--label", f"Omarchy Calendar: {account}",
         "service", GRAPH_SECRET_SERVICE, "account", account],
        input=trim_cache_blob(blob), text=True, check=True)


def main():
    with open(CONFIG_PATH) as f:
        config = json.load(f)
    sources = config.get("sources", []) if isinstance(config, dict) else config
    graph_sources = [s for s in sources if s.get("type") == "graph"]
    if not graph_sources:
        print("No graph-type sources configured in calendar-sources.json.")
        return 1

    for source in graph_sources:
        name = source.get("name", "Outlook")
        client_id = source.get("clientId", "")
        tenant_id = source.get("tenantId", "")
        if not client_id or not tenant_id:
            print(f"Skipping {name}: missing clientId/tenantId.")
            continue

        print(f"\n=== Signing in: {name} ===")
        cache = msal.SerializableTokenCache()
        app = msal.PublicClientApplication(
            client_id, authority=f"https://login.microsoftonline.com/{tenant_id}", token_cache=cache)
        flow = app.initiate_device_flow(scopes=GRAPH_SCOPES)
        if "user_code" not in flow:
            print(f"Could not start device flow for {name}: {flow.get('error_description', flow)}")
            continue

        print(flow["message"])
        result = app.acquire_token_by_device_flow(flow)
        if "access_token" not in result:
            print(f"Sign-in failed for {name}: {result.get('error_description', result)}")
            continue

        secret_store(name, cache.serialize())
        print(f"{name}: signed in. Token stored in the system keyring.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
