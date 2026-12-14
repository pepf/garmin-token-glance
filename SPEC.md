# Token Glance — spec

A glance on my Garmin Venu 4 showing how much of my Claude subscription limits
I have used. Personal, sideloaded build first; store release and other
providers are later and must not add code now.

Supersedes `../garmin-ext/claude-glance/plan.md`. That project is reference
material only: about 4,000 lines for a pairing relay, a timeline protocol and a
chart, with no data source ever built. This version targets roughly 300 lines
and starts from the data source.

## Decisions

| Question | Decision |
|---|---|
| Metric | Subscription limit usage: 5-hour and 7-day percentage plus reset time. No cost, no token counts. |
| Audience | Me. Keep two seams for a store release (below), build nothing else for it. |
| Backend | One small Nitro server in one Docker image, so people can host it where it suits them. First ran as a Cloud Function in my `token-glance` GCP project. |
| Tap-through | Three pages: the numbers, a summary in words, then daily history. |
| History | Day-level only, kept by the relay: percent of the weekly limit used per day, about two months. The watch shows this week against last week, styled like the native weekly charts. Hourly detail is what the main pages are for. |

## How it works

```
timer or scheduler ──poll──▶ relay (Nitro, Docker) ──GET /usage──▶ watch
 (every 10 min)        │                                        (every 5 min)
                       └─ one minimal Claude Code turn via the Agent SDK
```

The limit numbers are account-wide, so one poller covers the desktop app, the
terminal and claude.ai. Nothing runs on the Mac.

### Payload

The same JSON travels both hops and is all the watch ever stores.

```json
{"h5":42,"r5":1774209600,"d7":78,"r7":1774600000,"ts":1774200000,"days":[9,0,14,22,6]}
```

- `h5`, `d7`: integer percent used, 0-100. Either may be absent.
- `r5`, `r7`: reset time, unix seconds.
- `ts`: set by the relay on write.
- `days`: percent of the weekly limit used per calendar day, newest last, at
  most 62. The last entry is the day of `ts` in the relay's `TZ`. Under 200
  bytes.

## 1. Poller: inside the relay

There is no separate sender. Every 10 minutes the relay reads the limits
itself: from a Nitro scheduled task on hosts that stay up, or when an outside
scheduler (Cloud Scheduler on Cloud Run) POSTs to `/poll` on hosts that scale
to zero (`BUILTIN_CRON=off`):

1. Run one stripped-down Claude Code turn through the Node Agent SDK
   (`@anthropic-ai/claude-agent-sdk`): Haiku, one-line system prompt, no
   tools, no settings, no session persistence. It authenticates with the
   long-lived token from `claude setup-token`, supplied as
   `CLAUDE_CODE_OAUTH_TOKEN` from the host's secrets.
2. Take the `rate_limit_event` message. `rate_limit_info.unifiedWindows` holds
   `five_hour` and `seven_day`, each with `utilization` (a fraction, 0.03 =
   3%) and `resetsAt` (unix seconds). `unifiedWindows` is not in the SDK's
   published types.
3. Write `{h5, r5, d7, r7, ts, days}` to the document. If the event is
   missing the request fails with a 500 and nothing is written.

### Daily history

`days` is built from the previous document on every poll, so it needs no
storage of its own:

- Days that passed with no poll get a 0, then the series is cut to 62 entries,
  enough for a calendar month against the last should the watch want it.
- Today's entry grows by the rise in `d7` since the previous poll. Once the
  previous `r7` has passed, the window has reset and all of the new `d7` is new
  usage. A drop within a window counts as 0, never as negative usage.
- Days sum into weeks and months: a full week of the entries is that week's
  weekly-limit percentage, give or take a reset falling mid-week.
- `utilization` comes with two decimals (0.05), so the raw value is no finer
  than the whole percent; per-poll rises are 0 or a few points.
- A sum of 5-hour rises was considered and left out: it adds a second series
  without a question it answers better.
- The day starts at midnight in `TZ` (an IANA name such as
  `Europe/Amsterdam`, required, checked at start). It should be where the
  watch is; the watch places the series by the date of `ts` on its own clock.

Measured: 3 to 7 seconds per poll and under 1,000 Haiku tokens, so roughly
140k Haiku tokens a day against my own limit.

The Claude token is valid for one year and can be revoked at
claude.ai/settings/claude-code. It lives in the host's secrets and in
`~/.claude/token-glance/env` on the Mac (mode 600), nowhere else.

## 2. Relay: `relay/`

A [Nitro](https://nitro.build) v3 server (`server/`), built with the
`node-server` preset into one Docker image. 1 GiB memory, because the Agent
SDK starts the Claude Code binary. That binary (about 375 MB, a child
process) is why the relay needs a container host and cannot run on edge or
serverless functions. `traceDeps` in `nitro.config.ts` copies it into the
build output, since the bundler cannot see the per-platform package.

| Request | Behaviour |
|---|---|
| `POST /poll` | Check bearer token. Read the limits (section 1), add `ts`, write to storage key `usage/<sha256(token)>.json`. |
| `GET /usage` | Check bearer token. Return the object, history included, or `204` if none. `Cache-Control: no-store`. |

- Auth is `Authorization: Bearer <token>`, compared against a single `TOKEN`
  env var. Never a query parameter: host access logs often record full URLs.
  An outside scheduler sends the same header.
- The token is 26 characters of `[a-z2-7]`, generated locally. That alphabet is
  the only one the Garmin Connect settings keyboard can type.
- Storage is Nitro's `useKV("data")`, the unstorage `fs` driver on `/data`:
  a Docker or Fly volume, or a Cloud Storage bucket mounted on Cloud Run.
  Other unstorage drivers (S3, Redis) are a one-line config change.
- `./relay/setup.sh` asks for the host and writes `DEPLOY.md` (gitignored)
  from `relay/deploy/<host>.md` plus the shared checks. Hosts: own Docker
  machine, Fly.io, Cloud Run, other Docker hosts.
- Considered and rejected: calling the Messages API directly and reading the
  `anthropic-ratelimit-unified-{5h,7d}-*` response headers that Claude Code
  turns into `rate_limit_event`. It would run anywhere, but a subscription
  token is only for the unmodified Claude Code binary (Claude Code legal and
  compliance page), so the request would have to pose as Claude Code.

The old `watch-glance-relay` service and its data should be deleted once this
one works. The old dev token was written to access logs and must not be reused.

## 3. Watch app: `watch/`

Monkey C, type `watch-app`, permissions `Communications` and `Background`.
Products are in `manifest.xml`.

The Instinct 3 Solar is 1-bit, 176x176, with a round subscreen over the top
right. Code that differs there is annotated `(:mono)`, the rest `(:color)`;
`monkey.jungle` excludes one of the two per device.

The Fenix 8 Solar and 9 Pro Solar have a 64-colour screen. Its colours are palette entries,
annotated `(:mip)` against `(:amoled)`: the AMOLED orange and red round to the
same entry, and the bar gradient turns into bands.

| File | Job |
|---|---|
| `App.mc` | Registers the 5-minute temporal event, returns the views, saves background data to `Storage["snap"]`. |
| `Fetch.mc` | Background delegate. One `makeWebRequest`, one `Background.exit()` with the payload, on every path. |
| `GlanceView.mc` | Draws the glance from `Storage["snap"]`. |
| `GlanceViewMono.mc` | The same glance for the Instinct, kept left of the subscreen. |
| `Pages.mc` | The three pages behind the glance, for the system `ViewLoop`. |
| `DetailView.mc` | Draws the detail page from `Storage["snap"]`. |
| `SummaryView.mc` | Draws the summary page: headline and advice. |
| `Coach.mc` | Picks the headline and phrase from `Storage["snap"]`. |
| `HistoryView.mc` | Draws the history page from `days` in `Storage["snap"]`. |

Settings: `relayHost` and `token`, as app properties editable in Garmin
Connect. `resources/properties/properties.xml` is gitignored and holds my real
values so I never type them; `properties.example.xml` is committed.

One build variant. No mock data: the simulator fetches from the real relay,
which I can seed with `curl`.

### Glance

Native Venu glances are a card with an icon in a round panel on the left,
then a title, one large value and at most one thin graphic, in white with a
single accent colour. This follows that. The card and its gradient are drawn
by the system: the glance must not clear or fill its background. The left
panel shows the launcher icon, so that is a one-colour glyph (an orange
starburst), not a chart.

```
 Claude                    7d 78%
 42%   2h 10m
 ━━━━━━━━━━━━│───────────────────     5h bar, │ = pace
 ━━━━━━━━━━━━━━━━━━━━━━━━│───────     7d bar, thinner
```

- **Title row:** `Claude` in the glance font, white like native titles.
  Weekly percentage right aligned, grey.
- **Value row:** 5-hour percentage in the glance number font, white. Next to
  it, time until the 5-hour reset, grey.
- **Bars:** 5-hour bar, then a thinner 7-day bar. Fill is Claude orange
  (`0xD97757`), turning red at 90 or above. Track is dark grey. The fill has a
  subtle gradient like native glance bars: full colour at the start, lightening
  toward the tip.
- **Pace tick:** a small white tick on each bar at the fraction of the window
  that has elapsed (`1 - (reset - now) / window`). Fill past the tick means I
  am burning faster than the window allows. This is the one addition over the
  old glance and the main reason to look at it.

Time handling happens at draw time on the watch, so the glance stays right
without fresh data:

- Countdowns are computed from `r5` / `r7` and the watch clock.
- Once a reset time has passed, that window shows 0% until new data arrives.
- No dimming for age. The poller runs around the clock, so data is at most
  about 15 minutes old unless the phone is out of reach.

Other states, one line of grey text each: `Set up in Garmin Connect` (no token
or host) and `Waiting for data` (nothing fetched yet, or `204`).

### Detail page

Static. Swipe or press up/down for the summary page.

```
        Claude
   5 hours        42%
   ━━━━━━━│────────────
   resets in 2h 10m

   7 days         78%
   ━━━━━━━━━━━━━│──────
   resets Thu 14:00

     updated 3m ago
```

### Summary page

A headline and one casual line of advice, like the second page of native
glances. `Coach.pick()` is a list of states, most urgent first; the first match
wins. It looks at both percentages, how far each is from its pace tick, the time
left, and whether it is night.

- Each state has two or three phrases. The shown one changes every half hour.
- Phrases can contain live values: time to reset, percentages, and for a window
  over pace the time until it is used up at the current average rate.
- The headline is red when a window is at 90 or above, like the bars.
- Phrases must fit the Instinct: four lines, roughly 55 characters.
- Needs both windows; otherwise it shows `Waiting for data`.

### History page

Static, after the summary page. On colour screens it follows the native
weekly-chart glances: no title, a small icon near the top edge (the launcher
icon scaled to 8% of the screen, `HistoryIcon`), the unit, one big number, and
the chart in the rest of the screen.

```
            ✳
       Token usage
       10% avg.
   ─────────────────── 20%
    ▌▐ ▌▐
   ··▌▐···········▐····     even share of the week
   ─▌▐─▌▐────────▌▐─── 10
    ▌▐ ▌▐ ▌▐ ▌▐ ▌▐ ▌▐ ▌
   ───────────────────
    S  M  T  W  T  F  S
```

- One pair of bars per weekday: last week grey, this week orange. The week
  starts on the watch's first day of week.
- Rounded bar tops, a top-to-bottom gradient (flat on 64-colour screens), at
  most three gridlines with their values on the right.
- The big number is this week's average per day so far, against the dotted
  line at 100 / 7: a day that reaches it used an even day's share of the
  weekly limit. A chart of deviations from that line was considered and left
  out, because light days would fill it with long bars below.
- Tapping a day's column shows that day's number on its own, without `avg.`
  (last week's for a day this week has not reached); its letter turns white.
  Tapping it again, or elsewhere, brings the average back.
- Bars scale to the busiest day of the two weeks, never below 15, rounded up
  to whole gridlines.
- No month totals: the series supports them, but on the watch they were noise.
- Instinct (no touch): no icon, gridlines or gradient; last week's bars are
  outlines. The title reads `This week` with its total in the subscreen, and
  `Last wk` with last week's total below it. A past week with a missing day
  shows `--`.
- The watch keeps no history of its own: it shows the relay's series from the
  last snapshot. The relay polls with the phone out of reach, so its copy is
  the complete one, and the watch stores daily values only, at most 62.

## Seams kept for later

Only these. Each costs nothing now.

- **Store release:** token and host are settings, not constants; the relay
  keys its document by token hash, so many users is a change to the auth check
  only.
- **Timeline chart:** decided as day-level history kept by the relay (see the
  history page). Anything finer is not prepared for.
- **Other providers:** not prepared for.

## Build order

Each step ends in something I can see working.

1. **Prove the data.** Done, see below.
2. **Relay.** Deploy, then PUT and GET with `curl`.
3. **Poller.** Create the scheduler job, watch the stored object change.
4. **Glance.** Simulator first, both sizes, then sideload to the watch.
5. **Detail page.**
6. **Clean up** the old relay service and Firestore data.

## How the data source was chosen (2026-11-21)

- A statusline script only runs in the terminal CLI, not in the desktop app,
  which is where I mostly work. Rejected.
- Nothing on disk carries limit data, and hooks do not receive it.
- The account usage endpoint rejects the `setup-token` token: `403`, scope
  `user:profile` required. A direct Messages API call with it returns `429`.
- A headless Claude Code call with that token emits a `rate_limit_event` with
  both windows. Verified: it matched the desktop app's usage card. Chosen.
- First built as a launchd script on the Mac, then moved into the relay so it
  runs with the Mac off.

## Not yet verified

- `rate_limit_event` is not a documented contract. If a Claude Code update
  drops it, `/poll` returns 500 and the watch shows old data.
- `Graphics.FONT_GLANCE` and `FONT_GLANCE_NUMBER` exist for these devices.
  Check the SDK docs before using them.
- Battery cost of a 5-minute fetch. If it is noticeable, raise the interval;
  it is one constant.

## Lessons carried over from the old build

- Check every Monkey C API against the local SDK docs
  (`~/Library/Application Support/Garmin/ConnectIQ/Sdks/*/doc/`). Invented
  APIs were the main time sink. Build with `-l 3`.
- Foreground, glance and background are three separate binaries. Code needs
  `(:glance)` / `(:background)` annotations, and the app class needs typecheck
  exemptions on `getInitialView`, `getGlanceView` and `getServiceDelegate`.
- Glance and background each get 64 KB.
- Glance drawing area is about 274x128 (41mm) and 318x150 (45mm). Use
  `dc.getWidth()` / `dc.getHeight()`, never fixed pixels.
- `getFontHeight()` overstates number fonts by more than 2x. Do not size
  layout from it.
- The 41mm needs a 54x54 launcher icon, the 45mm 65x65.
- Simulator: reset all app data after changing property defaults; the
  background event only fires after clicking OK in its dialog; layout can only
  be judged by looking at it.
- Simulator, glance: `Settings > Glance Launch Mode > Launch in Glance Mode`,
  then relaunch. The glance opens at the top of the round screen, where the
  bezel clips its right side; drag down on the screen to scroll it to the
  centre before judging it. Tapping it opens the detail page.
- Simulator: `File > Kill App` before relaunching, or the old binary keeps
  running. `Reset All App Data` did not clear storage (SDK 9.2.0); with the app
  killed, remove `$TMPDIR/com.garmin.connectiq/GARMIN/APPS/DATA/CLAUDE-USAGE-*.DAT`
  and `.IDX` instead. Selecting a row in `Edit Persistent Storage` crashed the
  simulator.
- The developer key from the old project can be reused. Never commit it.
