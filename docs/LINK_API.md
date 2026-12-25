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
| `intents` | Read-only and computation commands on an explicit list (`ALLOWED_INTENTS` in `src/link_api.rs`); nothing that writes, deletes, or touches files, backups, the vault, tokens or settings |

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
Google Assistant App Actions, app shortcuts and in-app search. All of them arrive as deep links and run through
the intent bus, so the CLI and the GUI understand them the same way.

Any app or web page can open a link, so links only open screens, answer, or add
a new chart. None of them deletes or overwrites anything; keep it that way.

| Link | What it does |
|---|---|
| `parabola://v1/voice/person?name=Ana&details=born 3 March 1991 at 7:30 pm in Lagos` | Saves a person and opens their chart |
| `parabola://v1/voice/me?details=born 15 May 1990 at 14:30 in London` | Saves the user's own chart |
| `parabola://v1/voice/figure?name=Alexander Hamilton&details=born 11 January 1757 in Charlestown, Nevis` | Saves a public figure (`celebrity`) and opens the chart. The assistant supplies the birth details it found; without `details`, an already-saved chart opens by name |
| `parabola://v1/voice/open?name=Noah Kahan` | Opens a saved chart by the name someone says |
| `parabola://v1/open?feature=here_and_now` | Opens the chart of this moment at the user's location |
| `parabola://v1/open?feature=tonight` | Opens tonight's sky. Also `moon` (speaks its sign and phase too), `almanac`, `knowledge`, `people` |
| `parabola://v1/search?q=moon` | Searches people, techniques and the knowledge base |
| `parabola://v1/voice/moon` | Says the Moon's sign and phase |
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

## Live sessions

A live session lets people watch and work on one chart together: researchers
working privately, someone teaching a class, or a creator recording a video.
Open it from **Tools → Live session** or the people button on a chart.

**State, not pixels.** The host's chart travels as small `session.*` events.
Each guest's PARABOLA redraws the wheel itself, so it stays sharp and a screen
reader on either side reads the real chart. Guests follow the host's chart and
moment; everyone's pointer shows with their name; anyone can send a note or
raise a hand.

**Local only for now.** Sessions run over Link on `127.0.0.1`, so everyone is
on the same computer: a second window, a companion app, or a person sharing the
screen in a video call. Joining from another machine waits for the WebRTC
transport.

### Invites

The host makes one invite per person:

```
parabola-session://127.0.0.1:<port>/<session id>#plk_<token>
```

Each invite is a Link token with the `session` scope. Only the app can make
one: no scope name creates it. It is bound to one session, lasts at most 12
hours, and is revoked when the session ends or the host removes that person.
The app refuses an invite whose host is not loopback.

| Endpoint | What it does |
|---|---|
| `GET /v1/session` | The session as this guest sees it: title, people, recording, `you` |
| `GET /v1/session/journal?since=N` | Events after sequence N |
| `GET /v1/session/events?since=N` | The same as a live SSE stream (at most 24 open) |
| `POST /v1/session/events` | `{"kind": "...", "data": {...}}` |

Every other Link endpoint answers 404 to a session token.

### What guests can and cannot do

- **Allowed:** guests may post only `session.join`, `session.leave`,
  `session.consent`, `session.pointer`, `session.note` and `session.hand`.
  Anything else gets 403. Only the host publishes the chart, recording state
  and the end of the session.
- **Server-stamped:** the server stamps `from` and the name on every event, so
  no one can speak as someone else.
- **Size and count limits:**
  - guest events are capped at 16 KiB (413);
  - a session keeps at most 5,000 events and 24 guests;
  - Link's rate limits apply.
- **Chart privacy:** a shared chart carries only its moment, place, house
  system, zodiac and display settings. Notes, files and the rest of the case
  stay on the host.
- **Order:** posting before joining, or after the end, gets 409 or 410.

### Recording

- **Consent:**
  - recording starts only when every guest present has said yes;
  - someone who has not said yes cannot join while recording is on;
  - anyone withdrawing consent stops it at once.
- **Indicator:** a red badge shows throughout, and VoiceOver, TalkBack and
  Narrator announce the start and the stop.
- **Desktop recorder:** on Linux, macOS and Windows, the host's recorder
  captures PARABOLA's own window, not the screen. No OS screen-recording
  permission is needed, and other apps and notifications never appear. ffmpeg
  encodes it to H.264 MP4 at 30 fps (up to 1920 wide), with the microphone if
  the host turns it on.
- **Facecam:** a camera bubble, round or framed, can be dragged anywhere over
  the chart and is recorded as part of the picture.
- **Storage:**
  - files go to `recordings/` in the vault and are not encrypted, even in an
    encrypted vault;
  - the session's event journal is kept in `link/sessions/<id>.jsonl` (pointer
    moves excluded).
- **Phones and tablets:** use the system screen recorder.

### Still to come

- **WebRTC transport:** to join from other machines. Peers meet through LAN
  pairing or a signalling server the user chooses, with DTLS-SRTP end to end.
- **Shared camera and microphone tracks.**
- **Replaying a recording as a live chart** from its journal.
