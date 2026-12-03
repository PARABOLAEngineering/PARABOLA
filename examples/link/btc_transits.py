#!/usr/bin/env python3
"""Bitcoin prices against transits to Bitcoin's own chart, via PARABOLA Link.

Bitcoin's "birth" is its genesis block: 2009-01-03 18:15:05 UTC.

  export PARABOLA_TOKEN=plk_...      # Settings → PARABOLA Link → New token (read, series, rules)
  python3 btc_transits.py prices.csv         # CSV of date,price (any daily export)
  python3 btc_transits.py --coingecko        # or fetch the last year from CoinGecko

It pushes the prices, asks how BTC moved around each transit compared with
an ordinary day, and adds a rule: notify me when BTC moves 5% in 48 hours
within 3 days of an exact transit to its chart. Standard library only.
PARABOLA itself never goes online; this script does, only with --coingecko.
"""

import csv
import json
import os
import sys
import urllib.request

API = os.environ.get("PARABOLA_LINK", "http://127.0.0.1:47123")
TOKEN = os.environ.get("PARABOLA_TOKEN", "")
GENESIS_JD = 2454835.260474  # 2009-01-03 18:15:05 UTC


def call(method, path, body=None):
    req = urllib.request.Request(
        API + path,
        method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Authorization": f"Bearer {TOKEN}", "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.load(r)


def prices_from_csv(path):
    with open(path, newline="") as f:
        rows = list(csv.reader(f))
    out = []
    for row in rows:
        try:
            out.append([row[0].strip(), float(row[1].replace(",", ""))])
        except (ValueError, IndexError):
            continue  # header or blank line
    return out


def prices_from_coingecko():
    url = "https://api.coingecko.com/api/v3/coins/bitcoin/market_chart?vs_currency=usd&days=365&interval=daily"
    with urllib.request.urlopen(url, timeout=60) as r:
        return [[ms / 1000, price] for ms, price in json.load(r)["prices"]]


def main():
    if not TOKEN:
        sys.exit("Set PARABOLA_TOKEN (PARABOLA → Settings → PARABOLA Link → New token).")
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    points = prices_from_coingecko() if sys.argv[1] == "--coingecko" else prices_from_csv(sys.argv[1])
    print(f"Pushing {len(points)} prices…")
    print(call("POST", "/v1/series/btc", points))

    rep = call("GET", f"/v1/correlate?series=btc&jd={GENESIS_JD}&window_hours=72&bodies=Mars,Jupiter,Saturn,Uranus,Pluto")
    print(f"\nAverage 3-day move near a transit: {rep['meanAbsChangeNearTransits'] or 0:.2f}%")
    print(f"Average 3-day move on any day:     {rep['meanAbsChangeAnyDay'] or 0:.2f}%")
    print(f"({rep['transitsMeasured']} transits, {rep['daysMeasured']} days.) {rep['note']}\n")
    moves = [e for e in rep["events"] if e["changePct"] is not None]
    for e in sorted(moves, key=lambda e: -abs(e["changePct"]))[:10]:
        print(f"  {e['event']['utc'][:10]}  {e['event']['title']:<32} {e['changePct']:+6.1f}%")

    rule = {
        "name": "BTC big move near a transit",
        "series": "btc",
        "condition": {"kind": "change_pct", "pct": 5, "hours": 48},
        "chart": {"jdUt": GENESIS_JD},
        "nearTransitHours": 72,
    }
    print("\nRule saved:", call("POST", "/v1/rules", rule)["rule"]["id"])


if __name__ == "__main__":
    main()
