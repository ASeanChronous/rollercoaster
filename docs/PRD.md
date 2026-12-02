# PRD: Rollercoaster

| | |
|---|---|
| **Status** | Draft v0.4 |
| **Owner** | Sean (Traders Edge Group) |
| **Last updated** | 2026-12-02 (v0.4: rewritten against the app as built; blockers A–G fixed, H code-complete) |
| **Product** | Web app (Next.js) and iOS app (Flutter, in TestFlight). Android, macOS, Windows, Linux and web targets are scaffolded in the Flutter project but not released. |

---

## 0. What changed in v0.4

- **Rewritten against the code.** v0.1–v0.3 described a plan. This version describes what exists in the repository today, marks each feature as built, partial or not started (§6), and lists what stands between the app and a public launch (§8).
- **The iOS app exists.** A Flutter app with five tabs (Overview, Watchlist, Outage Map, Quick Report, Settings) was added, and its TestFlight pipeline first succeeded on 2026-12-01. It added features the web app doesn't have: the "Is It Me or Them?" diagnoser, a bill credit claimer, multi-location watchlists, a weather layer on the map, and an offline emergency guide.
- **Decisions made since v0.3** (§13): the name is **Rollercoaster** (final); there is **no budget yet for licensed data**; and the public launch **waits for real data** rather than going out as a labeled demo.
- **Data reality.** No free, commercially usable feed covers internet or mobile providers. Their status depends on our own users' reports until licensed data is affordable (§5).

## 1. Summary

Rollercoaster answers "Is it just me, or is it down?" for internet, mobile, TV, streaming, gaming, banking, cloud, social and power services in the United States. It combines its own users' outage reports with official provider status pages and, once licensed, third-party outage trackers, into one status per service: **No problems**, **Possible problems** or **Problems**. That status is worked out nationally, per state, and within 15 miles of a ZIP code. Around the status it adds what other trackers don't: a diagnosis of whether the problem is you, your provider or the service; help claiming a bill credit; severe-weather context; and tools that still work when your connection doesn't.

## 2. Problem

- **Fragmented signal.** No single tracker covers every provider and region. Users check Downdetector, OutageNow, GeoBlackout, FiberFinder and provider sites one by one.
- **Inconsistent language.** "Possible problems," "partial outage" and "12 reports in the last hour" mean different things on different sites.
- **Low precision.** Most trackers work at city or state level. Users care about their street.
- **Reactive only.** People find out about outages by noticing them. Few tools send personalized alerts.
- **No next step.** When something is down, users want to know whose fault it is, when it'll be fixed, what to do meanwhile, and how to get money back. Most trackers stop at "it's down."

## 3. Goals and non-goals

### Goals
1. One normalized, explainable status for every tracked service, nationally, per state and near a ZIP.
2. Detect outages within 5 minutes of a meaningful spike in any source.
3. Alert users about outages affecting their saved locations and providers, and again when service returns.
4. Let users report an outage in under 10 seconds, and treat those reports as a first-class signal.
5. Help users act: diagnose the cause, see an ETA, find a workaround, and claim a credit.

### Non-goals (v1)
- Coverage outside the US.
- Enterprise or NOC-grade SLA monitoring (a possible business tier later).
- Acting on a user's behalf with their provider. The credit claimer drafts a letter; the user sends it.
- Running our own network hardware. Lightweight server-side checks of major apps and websites are in scope as a P1 data source (§5.3).

## 4. Target users

| Persona | Need | Key features |
|---|---|---|
| **Home user** ("Is my Spectrum down?") | Quick confirmation and an ETA | ZIP lookup, status badge, troubleshooting, official updates |
| **Remote worker** | Know before a meeting, and have a fallback | Alerts, "Is It Me or Them?", hotspot guidance |
| **Gamer / streamer** | Is it my internet or the platform? | Diagnoser, platform pages, category filters |
| **Small business owner** | Card readers, VoIP and POS depend on internet | Multi-location watchlist, alerts, credit claimer |
| **Household manager** | Parents' house, kids' dorm, vacation home | Watchlist with one-tap switching |
| **Shopper comparing providers** | Which provider is most reliable here? | Reliability scores by ZIP (not built) |
| **Local journalist** | What's down in my region right now? | State dashboards, map; widgets and API later |

## 5. Data sources

### 5.1 What feeds the status today

| Source | State | Notes |
|---|---|---|
| **Rollercoaster user reports** | **Live** (web and iOS) | The only signal for internet and mobile providers today. Rate-limited, first-time reporters down-weighted, bursts from one network block discounted. |
| **Official status pages** (Discord, GitHub, Cloudflare, Fortnite/Epic, Zoom) | **Live** | Atlassian Statuspage format. Provider severity is followed: minor → Possible problems, major → Problems. None of the major internet or mobile providers publish an equivalent public feed. |
| **National Weather Service alerts** | **Live** (context only) | Public domain. Warnings likely to cause outages (tornado, hurricane, ice storm, high wind, flood, extreme heat, wildfire) appear on state and ZIP pages and on the iOS map. They never change a status on their own. |
| **Demo simulator** | On when `DEMO_MODE=true` | Generates realistic reports and incidents and plays the five aggregators below. Every page shows a "simulated" banner while it's on. |

### 5.2 Licensed aggregators (adapters built, waiting on agreements)

| Source | Contributes | Route to a license |
|---|---|---|
| **Downdetector** (Ookla) | Report volume and baselines for thousands of services | Enterprise data product; paid |
| **GeoBlackout** ([geoblackout.com/us](https://geoblackout.com/us)) | Street-level crowdsourced internet **and power** outages, refreshed every minute | GeoBlackout Pro, sold to telecom operators |
| **OutageNow** | Address-level reports and maps for 322 networks | Ask about a partner feed |
| **FiberFinder.ai** | Provider overview and regional reports; availability by address | Availability data would also power backup-ISP suggestions |
| **SpectrumOutage.org** | Spectrum-specific outage reports | Small unofficial site; contact the owner |

Each adapter is off until a feed URL and key are configured. None of these sites offer a public API, and scraping them is against their terms, so it's ruled out.

### 5.3 Checked and ruled out, or not yet built

- **Cloudflare Radar.** API data is CC BY-NC 4.0 (non-commercial). It can't be used on an ad- or affiliate-supported site without Cloudflare's permission. *Action: ask Cloudflare.*
- **IODA (Georgia Tech).** No published commercial terms. In two weeks of US data, its events were mostly small hosting networks and short telescope blips, not consumer providers. *Action: ask Georgia Tech; low priority.*
- **Server-side app and website checks (P1, recommended).** Rollercoaster's own scheduled checks that Netflix, banks, game services and similar sites respond. This is our own data with no licensing question. It covers apps and platforms, not home internet providers.
- **Power utilities.** Individual utility outage maps vary and most forbid automated use. PowerOutage.us is licensed. GeoBlackout Pro covers power if licensed.
- **FCC DIRS** (activated during disasters) and **FEMA/IPAWS**: free, worth adding for disaster context (P2).

**Consequence:** until licensed data is affordable, internet and mobile provider status depends on enough Rollercoaster users reporting in each area. Growth strategy (search traffic to service pages, the diagnoser and credit claimer as reasons to visit) is therefore also data strategy.

## 6. Features: specification and current state

Status key: ✅ built · 🟡 partial or has a known gap · ⬜ not started. Priority: **P0** = needed for public launch, **P1** = within 3 months of launch, **P2** = later.

### 6.0 At a glance

| Feature | Pri | Web | iOS |
|---|---|---|---|
| Unified status with confidence and sources (§6.1) | P0 | ✅ | ✅ shows server status |
| Service pages: curve, problem types, top places, history, troubleshooting (§6.2) | P0 | ✅ | ✅ |
| Outage map: red dots, state layer, filters (§6.3) | P0 | ✅ | ✅ plus zoom detail and weather overlay |
| Location: ZIP, state, GPS (§6.4) | P0 | ✅ | 🟡 ZIP and state only, no GPS |
| Overview by provider with category filters (§6.5) | P0 | ✅ | ✅ |
| Alerts (§6.6) | P0 | ✅ email (confirmed) and web push | ⬜ no push notifications |
| Crowd reporting with anti-abuse (§6.7) | P0 | ✅ | ✅ queued while offline, sent on reconnect |
| Troubleshooting (§6.8) | P0 | ✅ | ✅ |
| "Is It Me or Them?" diagnoser (§6.9) | P1 | 🟡 "probably not you" message only | ✅ |
| Bill credit claimer (§6.10) | P1 | ⬜ | ✅ real recorded outages or user-entered times |
| Multi-location watchlist (§6.11) | P1 | ⬜ | ✅ live status per place; stored on device only |
| Severe weather context (§6.12) | P1 | ✅ state and ZIP pages | ✅ banner and map overlay |
| Offline and low-data mode (§6.13) | P1 | ⬜ | ✅ labeled cache, report queue, emergency guide |
| Backup connectivity suggestions (§6.14) | P1 | ⬜ | 🟡 hotspot advice only |
| Accessibility (§6.15) | P0 | ✅ | not yet audited |
| Reliability scores, widgets, public API, predictive alerts (§6.16) | P2 | ⬜ | ⬜ |

### 6.1 Unified status model (P0) ✅

| Status | Label | Trigger |
|---|---|---|
| 🟢 | **No problems** | Report volume within the normal range and no source flags an issue |
| 🟡 | **Possible problems** | Reports ≥ 2× normal and statistically unlikely by chance (Poisson p < 10⁻⁴, at least 5 reports), **or** one other source flags an issue, **or** the provider confirms a minor issue |
| 🔴 | **Problems** | Reports ≥ 5× normal (p < 10⁻⁷, at least 8), **or** two or more independent sources agree, **or** the provider confirms a major outage |

As built:
- "Normal" is learned for each service, area and hour of the week from quiet periods, and learned once per 15-minute window so a slow-building outage isn't absorbed as normal.
- A crowd spike packed into one small area can't turn a whole state red. A nationwide signal only marks a state or ZIP as Possible problems until local reports rise too, and doesn't color the state map.
- Every status shows a confidence score, the sources behind it, and plain-language reasons.
- Testing on simulated traffic: about 4 false "possible" blips per day across ~2,700 service-and-area combinations. **Thresholds must be re-tuned on real data before launch.**

### 6.2 Service pages (P0) ✅
51 services across 9 categories. Each page shows the status and reasons, the provider's own update and ETA when given, a 24-hour report curve against the normal level (with a table view), problem-type breakdown, most-affected places, comments, 48-hour outage history, 24-hour uptime, troubleshooting steps and source attribution. The area can be switched between near me, my state and nationwide.

Gap: uptime covers 24 hours, not the 7/30/90 days in the original spec, because data isn't stored yet (§8).

### 6.3 Outage map (P0) ✅
- **Web:** red dots sized by report count, grouped into ~7-mile cells and only shown with 5 or more reports; a state status layer; filters by service, category and time (1 h, 6 h, 24 h); state outlines that still render if map tiles fail.
- **iOS:** the same data with detail that increases on zoom, heat halos, a tap-to-inspect panel for each cell, and a severe-weather overlay.
- **Map tiles:** the web app reads a tile URL set at build time (default: OpenStreetMap, which forbids heavy traffic). The iOS app defaults to Esri Dark Gray and lets users enter a MapTiler, Mapbox or CARTO key. **Tile licensing for both apps must be confirmed before launch (§8).**

### 6.4 Location (P0) 🟡
- **Web ✅:** "Use my location" (coordinates are matched to a ZIP and discarded), ZIP search and a state picker.
- **iOS 🟡:** ZIP and state entry, plus quick-switch between watchlist locations. No GPS.
- **Not built:** street-address search. Precision is the ZIP's 15-mile area.

### 6.5 Overview by provider (P0) ✅
Home screen with services sorted by severity, report counts, sparklines, "near me / nationwide" toggle, and category filters: Internet/ISP, Mobile, TV/Cable, Streaming, Gaming, Banking & Payments, Cloud & Dev, Social, Power. State dashboards list each state's top outages. Coverage is 51 services today, against a target of 322+ networks.

### 6.6 Alerts (P0) 🟡
- **Built (web):** subscribe by ZIP to any set of services, at "possible or worse" or "confirmed only". Each incident is one alert thread: opened, escalated and resolved (with duration). Delivered to the browser while a Rollercoaster tab is open, and to email.
- **Built (2026-12-02):** real email via Resend, sent only after the address is confirmed, with a working unsubscribe link and one-click unsubscribe header; web push that works with the browser closed; subscriptions and alert state saved in Postgres.
- **Gaps:** no iOS push, no SMS. The iOS watchlist isn't connected to alerts.

### 6.7 Crowd reporting (P0) ✅ web · 🟡 iOS
One-tap report with problem type, ZIP and optional comment. Anti-abuse: one report per device per service per 10 minutes, 12 per IP per hour, first-time reporters weighted 0.6, bursts from one network block weighted 0.1, profanity masked. The client IP is taken only from headers our own host sets, so it can't be faked to dodge limits.

iOS: problem types are limited to those the server accepts for the chosen service, and the full service list is available offline. A report that can't be sent is saved on the phone, labeled "Saved, not sent yet", and sent when the app next reaches the server (dropped after 2 hours as no longer current).

Gaps: no bot check (CAPTCHA/Turnstile), no "me too" button, no moderation queue.

### 6.8 Troubleshooting (P0) ✅
Provider-type checklists (internet, mobile, apps, gaming, banking, power). When an outage is confirmed near the user, the web page leads with "It's probably not you."

### 6.9 "Is It Me or Them?" diagnoser (P1) ✅ iOS
Three checks in a few seconds: can the phone reach the internet (via Cloudflare's and Google's public endpoints), is the chosen service down, and is a local internet provider down? The verdict is "It's them", "It's your provider (name)" or "It's your connection", with a recommended action. **Next:** bring it to the web app; it's the strongest reason to choose Rollercoaster over a plain status page.

### 6.10 Bill credit claimer (P1) 🟡 iOS
Lists outages Rollercoaster actually recorded for billed providers (internet, mobile, TV) in the user's state or nationwide (`/api/history`, last 48 hours), or lets the user enter the provider and times. Times can be adjusted to the user's own experience. Shows the prorated cost (monthly bill ÷ 720 hours × hours out) and drafts a request to copy into the provider's chat. The letter only cites Rollercoaster for outages it recorded and makes no claims about verification or provider policies. **Next:** longer history once data is stored (§8 F).

### 6.11 Multi-location watchlist (P1) ✅ iOS
Saved places (home, office, family) with a label, icon and main provider; one-tap switching in the location bar; each card shows that provider's live status near that place. Starts empty. Stored on the device only. **Next:** link to alerts, and add to web.

### 6.12 Severe weather context (P1) ✅
NWS warnings on web state and ZIP pages, and as a banner and map overlay on iOS, with a plain explanation of how storms cause outages.

### 6.13 Offline and low-data mode (P1) 🟡 iOS
- **Built:** when the server can't be reached, the last real status is shown with an "Offline mode" label and time; with no cache, the app says status is unavailable. Reports queue on the phone. An emergency guide works with no connection: hotspot steps, restart steps, and outage text codes verified on providers' own support pages (Xfinity: OUT to 266278; Frontier: OUTAGE to 70994).

### 6.14 Backup connectivity (P1) 🟡
Hotspot guidance exists (iOS emergency guide, troubleshooting). Provider alternatives by address need availability data (FiberFinder or the FCC Broadband Map) and are the main affiliate revenue opportunity (§11).

### 6.15 Accessibility (P0)
Web: status is always icon + label + color, chart table views, dark mode, keyboard focus styles, 390 px mobile layout. iOS: dark theme only; VoiceOver and Dynamic Type not yet checked.

### 6.16 Later (P2) ⬜
Reliability scores and provider comparison by ZIP · embeddable widgets · public API and business tier · scheduled-maintenance and storm-ahead warnings · SMS alerts.

## 7. Key user flows

1. **"Is it down?"** Open the app → location from GPS, ZIP or watchlist → status for nearby services → service page → report, or get alerts.
2. **"Is it me?"** Diagnoser → verdict in a few seconds → recommended action (wait, switch to hotspot, or restart equipment).
3. **Report.** Quick Report → service, problem, ZIP → submit → "You and N others nearby reported this."
4. **Get alerts.** Choose ZIP and services → choose email and/or browser → alerted on start, escalation and fix.
5. **Get money back.** After a confirmed outage → credit claimer → prorated amount and letter → paste into provider chat.

## 8. Launch blockers

Ordered by severity. A–E (trust failures in the iOS app) were fixed on 2026-12-01; the fixes also removed a hardcoded "Disruptions Reported" badge for ZIP 75001 in the watchlist and pre-filled sample watchlist places.

| # | Blocker | Where | Fix |
|---|---|---|---|
| A | ~~Fake outages shown as live~~ **Fixed 2026-12-01.** No sample data in the app; failures show the labeled cache or "Status unavailable"; caches from older builds are discarded; the map shows an error instead of an empty map; no invented weather warnings. | iOS | Covered by `mobile/test/honest_data_test.dart` |
| B | ~~False "report sent"~~ **Fixed.** Offline reports are queued and labeled "Saved, not sent yet". | iOS | Tested |
| C | ~~Credit letters for outages that didn't happen~~ **Fixed.** Real recorded outages or user-entered times; truthful letter. | iOS + `/api/history` | Tested |
| D | ~~Unverified carrier short codes~~ **Fixed.** Only codes documented by the provider remain; unverified support phone numbers removed. | iOS | Re-verify before adding codes |
| E | ~~SMS report with no recipient~~ **Fixed.** Removed until an SMS number and inbound handler exist. | iOS | — |
| F | ~~Data lost on every restart~~ **Fixed 2026-12-02.** Postgres write-through with reload on boot: reports (90 days), outage history (400 days), subscriptions and alert state, sent alerts (30 days), learned baselines. Demo data is never saved. | Web server | Restart test in `tests/persistence.test.ts` |
| G | ~~No real alerts delivery~~ **Fixed (web).** Email via Resend with confirm-your-address and one-click unsubscribe (RFC 8058); web push via VAPID with a service worker; sign-up rate limits; tokens stored hashed. **Still open:** iOS push (needs an APNs key and an app plugin). | Web server | `tests/alerts.test.ts`; confirm/unsubscribe checked in a browser |
| H | ~~Map tile licensing~~ **Code fixed.** One runtime setting (`MAP_TILE_URL`) drives web and iOS; iOS shows tile attribution; health check flags the OSM fallback. **Still open:** choose a provider and get a key (your decision). | Web + iOS | Tested |
| I | **No real internet-provider data** until enough users report, or licensed data is affordable. | Data | §5; launch with app/platform coverage strong and grow reports via search. |
| J | **Production deploy.** Now a checklist (README "Deploy"): attach Postgres, set secrets, deploy; `/api/health` reports each production setting as OK or to-do. Not yet run against your Fly account. | Ops | Your Fly account |
| K | **Legal review**: privacy policy (and App Store privacy label), terms, provider-name use, the claim letter's wording. | Legal | Before public launch or App Store review. |

Housekeeping: the repository's default branch is the development branch `claude/upbeat-einstein-1cs7ak` (create `main`); the Flutter project description still reads "A new Flutter project"; there are no automated tests for the mobile app beyond a startup test.

## 9. Privacy, trust and compliance

- **Location minimization:** GPS coordinates are matched to a ZIP and discarded; reports are stored with a ZIP and a ~7-mile cell; the map only shows cells with 5+ reports.
- **Identifiers:** a random device ID (browser storage or app storage); IPs are hashed for rate limiting.
- **Sources:** attribution wherever a source's data appears; no scraping; licensing recorded per source (§5).
- **Truthfulness:** demo and sample data must always be labeled. Blockers A–C are trust failures, not just bugs.
- **To do:** CCPA/CPRA privacy policy, account deletion and data export once accounts exist, App Store privacy label, TCPA rules if SMS alerts are added, and an independence disclaimer (already on web).

## 10. Architecture

**As built:**
- **Web/API:** Next.js 15 (TypeScript) on one always-on Fly.io machine. An in-process engine ticks every 60 seconds: polls sources, adds reports, recomputes national and per-state status, evaluates alerts, and pushes updates to browsers over server-sent events. Storage is in memory.
- **iOS:** Flutter app calling the same REST API (`/api/services`, `/api/services/:slug`, `/api/reports`, `/api/map`, `/api/weather`, `/api/geo`); local storage for watchlist, cache and settings. GitHub Actions builds and uploads to TestFlight (manual trigger).
- **Detection, sources, alerts:** pure detection module with 35 unit and engine tests; one adapter per source behind a flag.

**Target (unchanged in direction):** Postgres + PostGIS for entities and geography, a time-series store for report counts, a job queue for alerts, APNs and web push, and more than one server once state lives in the database.

## 11. Monetization

1. **Affiliate referrals** for backup connectivity and provider switching, the best fit with the "what do I do now?" moment (needs §6.14).
2. **Display ads** on high-traffic service pages, away from the status badge.
3. **Premium** (~$3–5/month): unlimited watchlist locations, SMS alerts, ad-free, full outage history for credit claims.
4. **Business tier:** multi-site monitoring, team alerts (Slack/Teams/webhooks), API.
5. **Data licensing** (later), once our own report volume is meaningful.

Note: any of these makes the site commercial, which rules out non-commercial data such as Cloudflare Radar without permission.

## 12. Release plan

| Phase | Scope | State |
|---|---|---|
| **0 – Foundations** | PRD, service registry, detection engine, source adapters, simulator | ✅ Done |
| **1 – MVP build** | Web P0 features; Fly.io deploy setup; official status pages; NWS weather | ✅ Done (deploy unverified) |
| **1b – iOS** | Flutter app, diagnoser, watchlist, credit claimer, weather overlay, offline guide; TestFlight | ✅ In TestFlight |
| **2 – Launch readiness** | ✅ Blockers A–G fixed (iOS push open); H needs a tile key. Database (F); email + push alerts (G); map tile license (H); server-side app checks (§5.3); production deploy (J); legal (K) | ⬜ Next |
| **3 – Private beta** | Real mode on; invite users in 2–3 metro areas to seed reports; tune thresholds on real data | ⬜ |
| **4 – Public launch** | Web + App Store; search-optimized service and state pages; diagnoser on web | ⬜ |
| **5 – Grow** | Licensed data when affordable; backup-ISP affiliate; reliability scores; widgets/API; Android | ⬜ |

## 13. Decisions log

| Date | Decision |
|---|---|
| 2026-10-12 | Scraping the named sites is ruled out; each needs a license or agreement. |
| 2026-11-14 | Wait for real data before public launch (no public demo). |
| 2026-11-14 | No budget yet for licensed data. |
| 2026-11-14 | "Rollercoaster" is the final name. |
| 2026-11-14 | Cloudflare Radar and IODA not integrated (licensing, data fit). |
| 2026-11 | Flutter for mobile; iOS first via TestFlight. |

## 14. Success metrics

| Metric | Target (6 months after public launch) |
|---|---|
| Detection latency (spike → 🟡/🔴) | p50 < 3 min, p95 < 5 min |
| Precision of 🔴 (later confirmed by the provider or 2+ sources) | ≥ 90% |
| Diagnoser verdicts users mark "right" | ≥ 80% |
| Monthly active users | 250k |
| Users with an alert or watchlist location | 20% of MAU |
| D30 retention of alert subscribers | ≥ 40% |
| Crowd reports per day | 10k+ |
| Metro areas with enough reports for provider status (≥ 1 report/hour baseline for top 3 ISPs) | 25 |
| Page load (LCP) on 3G | < 2.5 s |

## 15. Risks

| Risk | Mitigation |
|---|---|
| Not enough reports to detect provider outages | Search-optimized pages, diagnoser and credit claimer as reasons to visit, metro-by-metro beta, licensed data later |
| Trust damage from false or fake data | Fix blockers A–E; always label demo/sample data; confidence scores and visible reasons; tune on real data |
| Source owners refuse or change terms | Adapters behind flags; own reports, official pages and own app checks as the base |
| Brigading or fake reports | Rate limits, reputation weighting, burst detection; add bot check |
| Trademark complaints over provider names | Factual, descriptive use; no logos; legal review |
| Traffic spikes during big outages | Cached pages; move state to a database so more than one server can run |
| App Store rejection | Privacy label, no misleading data, working links and features only |

## 16. Open questions

1. Will GeoBlackout Pro or OutageNow offer a feed at a price that fits a pre-revenue product?
2. Will Cloudflare grant Radar data for a commercial site?
3. Which 2–3 metro areas for the private beta?
4. Accounts: are anonymous reports enough, or is sign-in needed for watchlist sync and credit history?
5. Android release timing.

---

## Appendix A: Original request → where it lives

| Requested | Section | State |
|---|---|---|
| Live status, outage maps, service pages | §6.1–6.3 | ✅ |
| "No problems / Possible problems / Problems" | §6.1 | ✅ |
| Address-level precision | §6.4 | 🟡 ZIP-level (15 miles) |
| Real-time reporting curves | §6.2 | ✅ |
| Monitoring of 322 networks | §6.5 | 🟡 51 services |
| Overview by provider, counts, region reports, category filters | §6.5 | ✅ |
| Red dots, ZIP search, troubleshooting, state-by-state | §6.3–6.4, §6.8 | ✅ |
| GPS, state selection, crowd reporting | §6.4, §6.7 | ✅ web; iOS has no GPS |
| Notifications | §6.6 | 🟡 |
