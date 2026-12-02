# Rollercoaster

An outage aggregator for the US. It combines crowd reports with third-party outage trackers and official status pages, and turns them into one status per service: **No problems**, **Possible problems** or **Problems**. That status is worked out nationally, per state, and within 15 miles of a ZIP code.

The product spec is in [`docs/PRD.md`](docs/PRD.md). This codebase implements the MVP (Phase 1 / P0).

## Run it

```bash
npm install
npm run dev        # http://localhost:3000
npm test           # unit + engine tests
npm run lint       # type check
npm run build && npm start
```

Copy `.env.example` to `.env.local` to change settings. With the defaults the app runs in **demo mode**: it simulates crowd reports, outage incidents and the five licensed sources, so every feature works without data agreements. On startup it seeds a Spectrum outage in Dallas, a nationwide PlayStation Network outage, Verizon issues in New York and a power outage in Miami, plus 24 hours of history.

## What's built

| PRD feature | Where |
|---|---|
| Unified status model with baselines, multi-source fusion and confidence (§6.1) | `src/lib/detection.ts` |
| Service pages: 24-hour report curve, problem types, top locations, history, uptime, official updates and ETA (§6.2) | `/status/[slug]` |
| Live map with red dots (k-anonymous cells) and a state-by-state layer; filter by service, category and time window (§6.3) | `/map` |
| GPS detection, ZIP search, state selection (§6.4) | `src/components/LocationBar.tsx` |
| Overview by provider with outage counts and category filters; state dashboards (§6.5) | `/`, `/states`, `/states/[code]` |
| Alerts by ZIP and service: opened, escalated and resolved (with duration); browser and email (§6.6) | `/alerts`, `src/lib/alerts.ts` |
| Crowd reporting with rate limits, first-time down-weighting, burst detection and profanity masking (§6.7) | `src/lib/abuse.ts`, `/api/reports` |
| Troubleshooting tips per service, plus "it's probably not you" when an outage is confirmed nearby (§6.8) | `src/lib/services.ts` |
| Accessibility: status shown as icon + label, chart table view, dark mode, mobile layout (§6.15) | `src/app/globals.css` |
| Privacy: GPS → ZIP only, reports snapped to ~7-mile cells, map shows cells with 5+ reports (§8) | `src/lib/geo.ts`, `Engine.mapCells` |

### How detection works

Each tick (60 s by default) the engine polls the enabled sources, adds new crowd reports and recomputes every service, nationally and in every state. ZIP-level status is computed on request. A service is flagged when:

- **Crowd reports** are at least 2× (possible) or 5× (problems) the learned normal for that service, area and hour of the week. The count must also be statistically unlikely by chance (Poisson tail p < 10⁻⁴ / 10⁻⁷), so small services don't flicker.
- **One other source** flags it (possible), **two or more independent sources** agree (problems), or **the provider confirms** it (problems).
- A **nationwide signal** only colors a state or ZIP as "possible" until local reports rise too. A crowd spike packed into one small area can't turn a whole state red.

### Data sources

| Source | Adapter | Status |
|---|---|---|
| Downdetector, OutageNow, SpectrumOutage.org, FiberFinder, GeoBlackout | `src/lib/sources/licensed.ts` | Off until a data agreement supplies `SOURCE_<ID>_URL` and `_KEY`. Simulated in demo mode. |
| Official status pages (Atlassian Statuspage format: Discord, GitHub, Cloudflare, Zoom, Epic Games) | `src/lib/sources/statuspage.ts` | Live. On in `fly.toml` (`SOURCE_STATUSPAGES_ENABLED`). The provider's own severity is followed: minor → possible problems, major → problems. |
| National Weather Service alerts | `src/lib/weather.ts` | Live (`WEATHER_ALERTS_ENABLED`). Context only: shows warnings likely to cause outages on state and ZIP pages; never changes a status. Public domain. |
| Rollercoaster user reports | `/api/reports` | Live |

**Checked and not used:** Cloudflare Radar's API data is CC BY-NC 4.0 (non-commercial), so it needs Cloudflare's permission on an ad- or affiliate-supported site. IODA (Georgia Tech) publishes no commercial terms, and its US events are mostly small hosting networks rather than consumer ISPs.

None of the five aggregators publish a public API, and scraping is against their terms. Each licensed feed is mapped into a neutral JSON contract (documented in `licensed.ts`), so adding a partner only means writing a field mapping.

### API

`GET /api/services?zip=|state=` · `GET /api/services/:slug?zip=|state=` · `POST /api/reports` · `GET /api/map?minutes=60|360|1440&service=&category=` · `GET /api/states` · `GET /api/geo?zip=` or `?lat=&lng=` · `POST|GET|DELETE /api/alerts` · `GET /api/stream` (server-sent events) · `GET /api/sources`

## Deploy (Fly.io)

The app has to run as **one long-running server**. The engine keeps its data in memory and recomputes on a timer, and browsers hold a live connection for updates. Serverless hosts (Vercel, Netlify) won't work. `fly.toml` keeps exactly one machine always on.

1. Install the Fly CLI and sign in:
   ```bash
   curl -L https://fly.io/install.sh | sh    # macOS: brew install flyctl
   fly auth signup                           # or: fly auth login
   ```
2. In `fly.toml`, change `app = "rollercoaster-outages"` to a unique name. `primary_region = "dfw"` (Dallas) is a reasonable central-US default.
3. Create the app and deploy it as a single machine:
   ```bash
   fly apps create <your-app-name>
   fly deploy --ha=false
   ```
   `--ha=false` matters: by default Fly starts two machines, and each would show different data. If you ever end up with two, run `fly scale count 1`.
4. Open it with `fly open`. It's served at `https://<your-app-name>.fly.dev`. Check `/api/health` and `fly logs` if something looks wrong.
5. **Database.** Create a Postgres database and attach it; Fly stores its address as the `DATABASE_URL` secret, and the app creates its tables on first start:
   ```bash
   fly postgres create --name <your-app-name>-db --region dfw
   fly postgres attach <your-app-name>-db
   ```
   Any Postgres works (Neon, Supabase, etc.): set it yourself with `fly secrets set DATABASE_URL=postgres://...`.
6. **Email alerts.** Create a [Resend](https://resend.com) account, verify your sending domain, then `fly secrets set RESEND_API_KEY=re_...` and set `EMAIL_FROM` in `fly.toml`.
7. **Web push.** Run `npx web-push generate-vapid-keys` once. `fly secrets set VAPID_PRIVATE_KEY=...`, and put `VAPID_PUBLIC_KEY` and `VAPID_SUBJECT` (a `mailto:` address) in `fly.toml`.
8. **Map tiles.** OpenStreetMap's public servers forbid production traffic. Get a key from a tile provider such as [MapTiler](https://www.maptiler.com/cloud/), restrict it to your domain and app, and set `MAP_TILE_URL` and `MAP_TILE_ATTRIBUTION` in `fly.toml`. Both the website and the iOS app read them from the server at runtime, so changing provider needs no rebuild.
9. **Public URL.** Set `PUBLIC_URL` in `fly.toml` to the site's address; it's used in email links.
10. Run `fly deploy --ha=false`, then open `/api/health`. Its `readiness` section lists each production setting as OK or still to do.
11. **Custom domain (optional):** `fly certs add www.example.com`, then add the DNS records it prints at your domain registrar.

**Cost:** one `shared-cpu-1x` machine with 512 MB (the app uses about 230 MB) plus the smallest Postgres, a few dollars a month each (see [fly.io/pricing](https://fly.io/pricing)). Resend's free tier covers early email volume.

**Settings** go in `[env]` in `fly.toml`; secrets go in with `fly secrets set`. All of them are listed in `.env.example`. Keep `DEMO_MODE = "true"` until you launch on real data, so the "simulated" banner stays up.

**What's saved.** With a database attached, real user reports (90 days), outage history (400 days), alert subscriptions and their state, sent alerts (30 days) and learned "normal" levels survive restarts and deploys. In demo mode, simulated outages and baselines are never saved, so they can't leak into the real record. Management tokens are stored only as hashes.

**Still one machine.** The engine runs in one process; keep `--ha=false`. Running several machines needs alert evaluation moved to a single worker first.

To build and run the same image locally: `docker build -t rollercoaster . && docker run -p 3000:3000 rollercoaster`.

## Not production-ready yet

- **iOS push notifications** need an Apple Push Notification key and a push plugin in the app. Web push and email work now.
- **No accounts.** Alert subscriptions are managed with a secret token kept in the browser.
- **Detection thresholds** are starting values. Backtest them against real outage data before launch.
- The diagnoser, credit claimer and watchlist exist in the iOS app but not yet on the website. SMS alerts, backup ISP suggestions, reliability scores and widgets aren't built.

**Testing in a sandbox behind an HTTP proxy:** Node's built-in `fetch` ignores proxy settings unless you set `NODE_USE_ENV_PROXY=1`. Hosts like Fly connect directly and don't need it.
