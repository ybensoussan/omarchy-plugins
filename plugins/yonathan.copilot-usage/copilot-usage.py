#!/usr/bin/env python3
"""Copilot AI credit usage per org (GitHub Billing > AI usage), via `gh api`."""
import datetime, json, os, re, subprocess
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9-]{0,38}$")


def gh(path):
    r = subprocess.run(["gh", "api", path], capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        raise RuntimeError((r.stdout + r.stderr).strip().splitlines()[0][:120])
    return json.loads(r.stdout)


def totals(items):
    return {
        "credits": sum(i.get("grossQuantity", 0) for i in items),
        "included": sum(i.get("discountQuantity", 0) for i in items),
        "additional": sum(i.get("netAmount", 0) for i in items),
    }


def usage(org, query):
    return gh(f"organizations/{org}/settings/billing/ai_credit/usage?{query}").get("usageItems", [])


def safe(fn, default):
    try:
        return fn()
    except Exception:
        return default


def org_usage(org, per_seat):
    now = datetime.datetime.now(datetime.timezone.utc)
    ym = f"year={now.year}&month={now.month}"
    seats = gh(f"orgs/{org}/copilot/billing").get("seat_breakdown", {}).get("total", 0)

    items = usage(org, ym)
    out = {"year": now.year, "month": now.month, "day": now.day, "org": org, "seats": seats, "pool": seats * per_seat, **totals(items)}

    models = {}
    for i in items:
        models[i["model"]] = models.get(i["model"], 0) + i["grossQuantity"]
    out["models"] = [{"model": m, "credits": c} for m, c in sorted(models.items(), key=lambda x: -x[1])[:5]]

    budgets = safe(lambda: gh(f"organizations/{org}/settings/billing/budgets").get("budgets", []), [])
    b = [x for x in budgets if x.get("budget_product_sku") == "ai_credits"]
    out["budget"] = b[0]["budget_amount"] if b else None

    days = list(range(1, now.day + 1))

    def day_row(day):
        rows = safe(lambda: usage(org, f"{ym}&day={day}"), [])
        gross = sum(i["grossAmount"] for i in rows)
        net = sum(i["netAmount"] for i in rows)
        return {"day": day, "gross": round(gross, 2), "additional": round(net, 2)}

    def user_row(u):
        t = totals(safe(lambda: usage(org, f"{ym}&user={u}"), []))
        return {"login": u, **t}

    seat_logins = []
    for page in range(1, 6):
        s = safe(lambda: gh(f"orgs/{org}/copilot/billing/seats?per_page=100&page={page}").get("seats", []), [])
        seat_logins += [x["assignee"]["login"] for x in s]
        if len(s) < 100:
            break
    logins = [u for u in seat_logins if NAME_RE.match(u)]

    with ThreadPoolExecutor(8) as ex:
        out["daily"] = list(ex.map(day_row, days))
        rows = list(ex.map(user_row, logins))
    out["users"] = sorted([r for r in rows if r["credits"] > 0], key=lambda r: -r["credits"])[:8]
    out["activeUsers"] = sum(1 for r in rows if r["credits"] > 0)
    return out


def main():
    with open(os.path.join(HERE, "config.json")) as f:
        cfg = json.load(f)
    per_seat = cfg.get("includedCreditsPerSeat", 1900)
    res = []
    for org in [o for o in cfg.get("orgs", []) if NAME_RE.match(o)]:
        try:
            res.append(org_usage(org, per_seat))
        except Exception as e:
            res.append({"org": org, "error": str(e)})
    print(json.dumps(res))


main()
