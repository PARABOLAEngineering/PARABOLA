# Connecting outside data to PARABOLA

A case spreadsheet can be **connected** to an address on the internet. It loads its
rows from there, and **Refresh** (the ⟳ button in the sheet) fetches them again.
Anything with dates can then be graphed, drawn as candles, overlaid with retrograde
stations, ingresses and lunations, and cast as a chart one row at a time.

PARABOLA contacts only the address you enter, only when you connect or refresh. The
address is stored with the sheet, inside your case, and travels with backups and sync.

## How to connect

1. Open a case → **Sheets** → **Connect a source**.
2. Paste the address, or tap **Use** on one of the examples.
3. Leave the format on **Detect format**, or pick CSV, RSS / Atom or JSON.
4. **Connect**. The sheet opens with the rows filled in; **Save** keeps it.

## What works

| Format | What it becomes | Good for |
|---|---|---|
| **CSV** (comma, semicolon or tab; first row = column names) | the table as is | price history, broker and exchange exports, a published Google Sheet, any data you host |
| **RSS 2.0 / RSS 1.0 / Atom** | one row per item: Date, Title, Link, Summary | news, blogs, podcasts, YouTube channels, mundane event tracking |
| **JSON** | a list of records → one row each; `[[timestamp, value], …]` pairs → Date, Value | public APIs (crypto, weather, open data) |

Dates in RSS feeds and millisecond or second timestamps in JSON are turned into
ISO dates, so they graph and overlay without any work.

## Markets

A sheet with columns named **Date** (or timestamp/time/day), **Open**, **High**,
**Low** and **Close** offers a **Candles** graph. Examples:

- Daily prices, CSV:
  `https://www.alphavantage.co/query?function=TIME_SERIES_DAILY&symbol=IBM&apikey=demo&datatype=csv`
  The `demo` key only serves IBM; a free key from alphavantage.co serves any symbol
  (change `symbol=` and `apikey=`).
- Bitcoin, JSON (closing prices only):
  `https://api.coingecko.com/api/v3/coins/bitcoin/market_chart?vs_currency=usd&days=365&interval=daily`
- Your own trades: start from the **Trade ledger** template, or export from your broker
  as CSV and paste it with **Import CSV**.

The **Chart** column at the right of a dated sheet casts that row's moment as a
chart. Its header picks the place: your location, or New York, London, Frankfurt,
Tokyo, Hong Kong or Chicago. Rows with only a date use that exchange's opening bell
(standard time), or local noon for your location; rows with a time use it exactly.

For study and research only. Nothing in PARABOLA is financial advice.

## Your own data

- **Google Sheets**: File → Share → Publish to web → choose the sheet → **CSV** → copy
  the link.
- **A file on your own server or a public cloud folder**: any direct link to a
  `.csv`, `.json` or `.xml` file.
- **APIs that need a key**: keys passed in the address (`?apikey=…`) work. Keys sent in
  a header, logins, and cookies don't.

## Limits

- 20 MB per fetch, 15 s to connect, 60 s to download.
- `http://` and `https://` only.
- Feeds are read with a lightweight tag parser; exotic XML (nested elements with the
  same name as an item field) may lose fields.
- No automatic background refresh: data changes only when you tap Refresh.
