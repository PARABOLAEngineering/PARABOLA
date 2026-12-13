# PARABOLA Link: the local API

Link lets anything on your own device use PARABOLA: a script, a spreadsheet,
Shortcuts or Tasker, a home dashboard, a web page you are building. Data goes
in (a price, a sleep score, a sensor reading), and astrology comes out (charts,
transits, how your data moved around them, notifications when a rule fires).

It follows PARABOLA's principles:

- **Off until you turn it on** (Settings → PARABOLA Link).
- **This device only.** It listens on `127.0.0.1`, never on the network.
- **PARABOLA never goes online for it.** Your script fetches what it wants and
  pushes it in.
- **Free and open**, with no account and no cloud. Everything lives in your vault.

## Security

| Threat | What stops it |
|---|---|
| Another device on your Wi-Fi | Listens on loopback only |
| A web page you visit (CSRF) | Any request with an `Origin` header is refused unless you allowed that exact origin; `Sec-Fetch-Site: cross-site` is refused |
| DNS rebinding | `Host` must be `127.0.0.1:<port>`, `localhost:<port>` or `[::1]:<port>`; repeated `Host`/`Origin`/`Authorization` headers are refused |
| Stolen database | Tokens are 256-bit random secrets stored only as BLAKE3 hashes and shown once |
| Guessing tokens | Constant-time comparison; 20 bad tokens a minute locks auth for a minute |
| A token doing too much | Scopes (below); vault, file, backup, token and shutdown commands are never reachable over HTTP, whatever the scope |
| Flooding | 10 requests/s per token (bursts of 40), 32 connections, 4 event streams, 1 MiB bodies, 16 KiB headers, 10 s timeouts; chunked bodies refused |
| Locked vault | Every authenticated request gets `423 Locked` until you unlock |
| After the fact | `link/audit.jsonl` in the vault records time, token id, method, path and status, never bodies or secrets |

Tokens, rules and server settings can be changed only in the app or the CLI.
The browser extension's native host refuses Link commands too.

### Scopes

| Scope | Allows |
|---|---|
| `read` | Read-only commands (`Get…`, `List…`, `Search…`, `Compare…`, `Find…`, …), series, transits, correlation, rules, alerts |
| `series` | Push and delete data series |
| `rules` | Create and delete notification rules |
| `events` | The live event stream, its journal, and adding namespaced events |
| `intents` | Any command except vault, file, token and shutdown ones |

## Endpoints

Send `Authorization: Bearer <token>`. Times may be Unix seconds, milliseconds
or ISO 8601. A chart is `case=<id>&chart=<id>` (a saved chart, primary by
default) or `jd=<Julian day UT>` (any moment, such as a company's founding).

| Method and path | Scope | What it does |
|---|---|---|
| `GET /v1/health` | none | `{"ok":true,"api":1}` |
| `GET /v1/me` | any | Your token's name and scopes |
| `POST /v1/intent` | by command | Any PARABOLA command as JSON (`{"GetCurrentSky":null}`) or text (`sky`) |
| `GET /v1/series` | read | Your series, with counts |
| `POST /v1/series/{name}` | series | Add points: `[[t, v], …]` or `[{"t":…, "v":…}]`; runs matching rules |
| `GET /v1/series/{name}?from&to&format=csv` | read | Points as JSON or CSV |
| `DELETE /v1/series/{name}` | series | Delete a series |
| `GET /v1/transits?jd\|case&from&to&bodies&aspects` | read | Exact transits to the chart (default Sun–Pluto without the Moon; conjunction, sextile, square, trine, opposition) |
| `GET /v1/correlate?series&jd\|case&window_hours&bodies&aspects` | read | How the series moved around each transit, against any day |
| `GET /v1/rules` · `POST /v1/rules` · `DELETE /v1/rules/{id}` | read · rules · rules | Notification rules |
| `GET /v1/alerts?format=ics` | read | Fired alerts, as JSON or a calendar feed |
| `GET /v1/events` | events | Server-sent events; resume with `Last-Event-ID` or `?after=` |
| `GET /v1/journal?after&limit` | events | The same events as a list, for replay |
| `POST /v1/events` | events | Add your own event: `{"type":"myapp.note","data":{…}}` (types need a namespace) |

### Rules

```json
{
  "name": "BTC big move near a transit",
  "series": "btc",
  "condition": {"kind": "change_pct", "pct": 5, "hours": 48},
  "chart": {"jdUt": 2454835.260474},
  "nearTransitHours": 72,
  "cooldownHours": 24
}
```

Conditions: `above {value}`, `below {value}`, `change_pct {pct, hours}`, and
`transit {hours}` (a transit to `chart` is exact within that many hours; checked
every 10 minutes). A fired rule shows as an ordinary PARABOLA notification,
appears in `/v1/alerts` and the event stream, and waits `cooldownHours` before
it can fire again.

## Examples

```sh
# Push a price
curl -H "Authorization: Bearer $PARABOLA_TOKEN" -d '[["2024-03-05", 68000]]' \
  http://127.0.0.1:47123/v1/series/btc

# Transits to Bitcoin's genesis chart this year
curl -H "Authorization: Bearer $PARABOLA_TOKEN" \
  "http://127.0.0.1:47123/v1/transits?jd=2454835.260474&from=2026-01-01&to=2026-12-31"

# Any command
curl -H "Authorization: Bearer $PARABOLA_TOKEN" -d 'sky' http://127.0.0.1:47123/v1/intent

# Subscribe in a calendar app on this machine
http://127.0.0.1:47123/v1/alerts?format=ics
```

`examples/link/btc_transits.py` does the whole Bitcoin study end to end.

On a headless machine, run the server from the CLI:
`parabola intent 'link("serveForever")'` (turn Link on first, and make
tokens with `Link {"action":"createToken"}` through `parabola intent`).

## App actions and assistant links

Siri, Google Assistant, Shortcuts, Tasker or any script can ask PARABOLA to
save a chart, open a chart, or save a moment. On iOS 16+/macOS 13+ the same
requests are registered as App Intents and App Shortcuts; on Android they are
Google Assistant App Actions. All of them arrive as deep links and run through
the intent bus, so the CLI and the GUI understand them the same way.

| Link | What it does |
|---|---|
| `parabola://v1/voice/person?name=Ana&details=born 3 March 1991 at 7:30 pm in Lagos` | Saves a person and opens their chart |
| `parabola://v1/voice/me?details=born 15 May 1990 at 14:30 in London` | Saves the user's own chart |
| `parabola://v1/voice/figure?name=Alexander Hamilton&details=born 11 January 1757 in Charlestown, Nevis` | Saves a public figure (`celebrity`) and opens the chart. The assistant supplies the birth details it found; without `details`, an already-saved chart opens by name |
| `parabola://v1/voice/open?name=Noah Kahan` | Opens a saved chart by the name someone says |
| `parabola://v1/open?feature=here_and_now` | Opens the chart of this moment at the user's location |
| `parabola://v1/voice/compat?with=Ana[&details=…]` | Reads a compatibility in plain language |
| `parabola://v1/voice/moment?name=Our first date` | Saves this moment as a chart |
| `parabola://v1/voice/moment?name=Declaration&at=4 July 1776&place=Philadelphia` | Saves any moment by date, time and place |

The two intents behind these links are also available over the local API and on
the command line:

```sh
parabola intent 'FindCase("Noah Kahan")'
parabola intent 'SaveMomentFromText("4 July 1776 at 12:00 pm in Philadelphia", "Declaration of Independence")'
```

`FindCase` matches a case id, title or chart label (exact first, then a prefix
such as a first name). `SaveMomentFromText` parses free text with the same
extractor as a shared chart and saves an event case.

## Toward shared and recorded sessions

Link's event journal is the timeline that collaborative sessions will build on.
Each event has a sequence number and a time, so a recording is the journal plus
any media, aligned on `atUnix`, and a late joiner catches up by replaying from a
sequence number.

The plan for live sessions between people:

1. **State, not pixels.** Each side runs PARABOLA locally. A session sends
   chart changes (moment, place, winding, layers, a note, a pointer) as small
   `session.*` events over a WebRTC data channel. Each side redraws the wheel
   itself, so it stays sharp and accessible, and a screen reader on either side
   reads the real chart.
2. **Media alongside.** Camera and microphone travel as ordinary WebRTC tracks.
   A "picture-in-picture" layout puts a face over the wheel the way short-video
   apps do. Recording muxes those tracks with the event journal, so a recording
   can be replayed as a live chart, not just watched.
3. **Signalling without a PARABOLA server.** Peers meet through the existing LAN
   pairing (QR or Chart Code) on the same network, or a signalling server the
   user chooses. Session keys come from the pairing; the media is DTLS-SRTP
   end to end.
4. **Consent is explicit.** Recording needs every participant's yes. A visible
   and spoken "recording" indicator shows throughout. Recordings are stored in
   the vault, encrypted when the vault is.

What exists now: the journal (`publish`, `events_since`, SSE with resume), and
namespaced custom events that a session layer or companion app can write. The
WebRTC transport, media and recording are not built yet.
