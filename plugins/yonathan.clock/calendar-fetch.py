#!/usr/bin/env python3
"""Fetch Outlook/Gmail calendars and cache a flat JSON event list.

Sources are configured in ~/.config/omarchy/calendar-sources.json:
  {"sources": [
    {"type": "ics", "name": "Gmail", "url": "https://...ics", "color": "#ea4335"},
    {"type": "graph", "name": "Outlook", "color": "#3b82f6",
     "clientId": "...", "tenantId": "..."}
  ]}

An "ics" source reads a published calendar feed directly. A "graph" source
reads full event details from Microsoft Graph using a token obtained by
running calendar-auth.py once; the refresh token lives in the system
keyring (secret-tool), not on disk in plain text.

Output is a single JSON object written to ~/.cache/omarchy-calendar.json:
  {
    "fetchedAt": <epoch seconds>,
    "errors": ["Outlook: fetch failed", ...],
    "events": [
      {"title": str, "start": epoch, "end": epoch, "allDay": bool,
       "location": str, "url": str, "calendar": str, "color": str, "dayKey": "yyyy-MM-dd"},
      ...
    ]
  }

Each source falls back to its last successful on-disk cache when the fetch
fails, so a flaky network leaves the previous day's data rather than nothing.
"""
import hashlib
import json
import os
import re
import subprocess
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone

import icalendar
import msal
import recurring_ical_events

GRAPH_SCOPES = ["Calendars.Read"]
GRAPH_SECRET_SERVICE = "omarchy-calendar"
MAX_GRAPH_PAGES = 20

CONFIG_PATH = os.path.expanduser("~/.config/omarchy/calendar-sources.json")
CACHE_DIR = os.path.expanduser("~/.cache")
OUTPUT_PATH = os.path.join(CACHE_DIR, "omarchy-calendar.json")

# How far back/forward events are expanded. Wide enough for the agenda and
# month-grid dots to cover a browse of a few months either way without
# re-fetching, narrow enough to keep recurrence expansion fast.
WINDOW_PAST_DAYS = 120
WINDOW_FUTURE_DAYS = 220

# Fields searched for a video-call link, in priority order.
CALL_LINK_FIELDS = ("X-MICROSOFT-SKYPETEAMSMEETINGURL", "LOCATION", "DESCRIPTION")
CALL_LINK_PATTERN = re.compile(
    r"https://(?:teams\.(?:microsoft|live)\.com|[\w.-]*zoom\.us|meet\.google\.com)/[^\s<>\"\\]+"
)

MAX_EVENTS_PER_SOURCE = 2000
MAX_TITLE_LEN = 300
MAX_LOCATION_LEN = 300
FETCH_TIMEOUT_SECONDS = 20

HIDDEN_TITLES = {"Free", "Away"}


def day_key(dt):
    return dt.strftime("%Y-%m-%d")


def source_cache_path(name):
    digest = hashlib.sha256(name.encode("utf-8")).hexdigest()[:16]
    return os.path.join(CACHE_DIR, f"omarchy-calendar-source-{digest}.ics")


def fetch_source_bytes(name, url):
    cache_path = source_cache_path(name)
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "omarchy-calendar/1.0"})
        data = urllib.request.urlopen(req, timeout=FETCH_TIMEOUT_SECONDS).read()
        os.makedirs(CACHE_DIR, exist_ok=True)
        with open(cache_path, "wb") as f:
            f.write(data)
        return data, None
    except Exception as exc:
        if os.path.exists(cache_path):
            with open(cache_path, "rb") as f:
                return f.read(), f"{name}: fetch failed, using cache ({exc})"
        return None, f"{name}: fetch failed, no cache ({exc})"


def extract_call_link(component):
    text = " ".join(str(component.get(field, "")) for field in CALL_LINK_FIELDS)
    match = CALL_LINK_PATTERN.search(text.replace("\\n", " "))
    return match.group(0).rstrip(".,)") if match else ""


def clamp(text, max_len):
    text = str(text)
    return text[:max_len] if len(text) > max_len else text


def events_for_source(name, color, raw_bytes, window_start, window_end):
    out = []
    try:
        cal = icalendar.Calendar.from_ical(raw_bytes)
    except Exception:
        return out, f"{name}: could not parse calendar"

    occurrences = recurring_ical_events.of(cal).between(window_start, window_end)
    for component in occurrences:
        if len(out) >= MAX_EVENTS_PER_SOURCE:
            break
        start = component.get("DTSTART").dt
        end_prop = component.get("DTEND")
        end = end_prop.dt if end_prop else start

        all_day = not isinstance(start, datetime)
        if all_day:
            start_dt = datetime(start.year, start.month, start.day, tzinfo=timezone.utc)
            end_dt = datetime(end.year, end.month, end.day, tzinfo=timezone.utc)
        else:
            start_dt, end_dt = start, end

        title = clamp(component.get("SUMMARY", "(no title)"), MAX_TITLE_LEN)
        if title in HIDDEN_TITLES or str(component.get("TRANSP", "")) == "TRANSPARENT":
            continue

        out.append({
            "title": title,
            "start": int(start_dt.timestamp()),
            "end": int(end_dt.timestamp()),
            "allDay": all_day,
            "location": clamp(component.get("LOCATION", ""), MAX_LOCATION_LEN),
            "url": extract_call_link(component),
            "calendar": name,
            "color": color,
            "dayKey": day_key(start_dt.astimezone()),
        })
    return out, None


def secret_lookup(account):
    try:
        out = subprocess.run(
            ["secret-tool", "lookup", "service", GRAPH_SECRET_SERVICE, "account", account],
            capture_output=True, text=True, timeout=10)
        return out.stdout if out.returncode == 0 and out.stdout else None
    except Exception:
        return None


def secret_store(account, blob):
    try:
        subprocess.run(
            ["secret-tool", "store", "--label", f"Omarchy Calendar: {account}",
             "service", GRAPH_SECRET_SERVICE, "account", account],
            input=trim_cache_blob(blob), text=True, timeout=10, check=True)
    except Exception:
        pass


def trim_cache_blob(blob):
    """Mirrors calendar-auth.py's trim: drop AccessToken/IdToken entries
    before writing back, so a token refreshed here never re-grows the
    stored secret past gnome-keyring's 8192-byte limit."""
    try:
        data = json.loads(blob)
    except Exception:
        return blob
    for key in ("AccessToken", "IdToken"):
        data.pop(key, None)
    return json.dumps(data)


def graph_datetime(value):
    # Graph returns e.g. {"dateTime": "2026-07-10T09:00:00.0000000", "timeZone": "UTC"};
    # requested with Prefer: outlook.timezone="UTC" so this is always UTC.
    text = str(value.get("dateTime", ""))
    if "." in text:
        text = text.split(".", 1)[0]
    return datetime.strptime(text, "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc)


def graph_events(source, window_start, window_end):
    name = str(source.get("name", "Outlook"))
    color = str(source.get("color", "#3b82f6"))
    client_id = source.get("clientId", "")
    tenant_id = source.get("tenantId", "")
    if not client_id or not tenant_id:
        return [], f"{name}: missing clientId/tenantId in calendar-sources.json"

    cache_blob = secret_lookup(name)
    if not cache_blob:
        return [], f"{name}: not signed in yet, run calendar-auth.py"

    cache = msal.SerializableTokenCache()
    cache.deserialize(cache_blob)
    app = msal.PublicClientApplication(
        client_id, authority=f"https://login.microsoftonline.com/{tenant_id}", token_cache=cache)
    accounts = app.get_accounts()
    if not accounts:
        return [], f"{name}: no cached account, run calendar-auth.py again"

    result = app.acquire_token_silent(GRAPH_SCOPES, account=accounts[0])
    if not result or "access_token" not in result:
        return [], f"{name}: token refresh failed, run calendar-auth.py again"
    if cache.has_state_changed:
        secret_store(name, cache.serialize())

    headers = {
        "Authorization": f"Bearer {result['access_token']}",
        "Prefer": 'outlook.timezone="UTC"',
    }
    query = urllib.parse.urlencode({
        "startDateTime": window_start.strftime("%Y-%m-%dT%H:%M:%S"),
        "endDateTime": window_end.strftime("%Y-%m-%dT%H:%M:%S"),
        "$top": "100",
        "$select": "subject,start,end,isAllDay,location,onlineMeeting,isCancelled",
        "$orderby": "start/dateTime",
    })
    url = f"https://graph.microsoft.com/v1.0/me/calendarview?{query}"

    events = []
    for _ in range(MAX_GRAPH_PAGES):
        if not url or len(events) >= MAX_EVENTS_PER_SOURCE:
            break
        try:
            req = urllib.request.Request(url, headers=headers)
            with urllib.request.urlopen(req, timeout=FETCH_TIMEOUT_SECONDS) as resp:
                payload = json.loads(resp.read())
        except Exception as exc:
            return events, f"{name}: Graph request failed ({exc})"

        for item in payload.get("value", []):
            if item.get("isCancelled"):
                continue
            try:
                start = graph_datetime(item.get("start", {}))
                end = graph_datetime(item.get("end", {}))
            except Exception:
                continue
            events.append({
                "title": clamp(item.get("subject") or "(no title)", MAX_TITLE_LEN),
                "start": int(start.timestamp()),
                "end": int(end.timestamp()),
                "allDay": bool(item.get("isAllDay")),
                "location": clamp((item.get("location") or {}).get("displayName", ""), MAX_LOCATION_LEN),
                "url": (item.get("onlineMeeting") or {}).get("joinUrl") or "",
                "calendar": name,
                "color": color,
                "dayKey": day_key(start.astimezone()),
            })
            if len(events) >= MAX_EVENTS_PER_SOURCE:
                break
        url = payload.get("@odata.nextLink")

    return events, None


def main():
    try:
        with open(CONFIG_PATH) as f:
            config = json.load(f)
        sources = config.get("sources", []) if isinstance(config, dict) else config
    except Exception as exc:
        print(json.dumps({"fetchedAt": int(datetime.now().timestamp()),
                           "errors": [f"could not read {CONFIG_PATH}: {exc}"], "events": []}))
        return

    now = datetime.now(timezone.utc)
    window_start = now - timedelta(days=WINDOW_PAST_DAYS)
    window_end = now + timedelta(days=WINDOW_FUTURE_DAYS)

    all_events = []
    errors = []
    for source in sources:
        name = str(source.get("name", "Calendar"))
        color = str(source.get("color", "#888888"))
        source_type = source.get("type", "ics")

        if source_type == "graph":
            events, error = graph_events(source, window_start, window_end)
            if error:
                errors.append(error)
            all_events.extend(events)
            continue

        url = source.get("url", "")
        if not url:
            errors.append(f"{name}: no url configured")
            continue
        raw, fetch_error = fetch_source_bytes(name, url)
        if fetch_error:
            errors.append(fetch_error)
        if raw is None:
            continue
        events, parse_error = events_for_source(name, color, raw, window_start, window_end)
        if parse_error:
            errors.append(parse_error)
        all_events.extend(events)

    all_events.sort(key=lambda e: e["start"])
    os.makedirs(CACHE_DIR, exist_ok=True)
    tmp_path = OUTPUT_PATH + ".tmp"
    with open(tmp_path, "w") as f:
        json.dump({"fetchedAt": int(now.timestamp()), "errors": errors, "events": all_events}, f)
    os.replace(tmp_path, OUTPUT_PATH)


if __name__ == "__main__":
    main()
