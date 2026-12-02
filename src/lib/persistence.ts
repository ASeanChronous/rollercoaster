// Durable storage (PRD §8 blocker F). The engine keeps working state in memory
// for speed; this layer writes real data through to Postgres and reloads it on
// boot, so reports, outage history, alert subscriptions and learned baselines
// survive restarts and deploys. Without DATABASE_URL it does nothing (local dev).

import pg from "pg";
import type { AlertMessage, Subscription, ThreadState } from "./alerts";
import type { IncidentRecord } from "./engine";
import type { CrowdReport, ProblemType, StatusLevel } from "./types";
import { HOUR } from "./time";

export interface BaselineRow {
  key: string;
  how: number;
  mean: number;
  n: number;
}

export interface Loaded {
  reports: CrowdReport[];
  incidents: IncidentRecord[];
  subscriptions: Subscription[];
  threads: { subscriptionId: string; slug: string; state: ThreadState }[];
  messages: AlertMessage[];
  baselines: BaselineRow[];
}

export interface Persistence {
  readonly kind: "postgres" | "memory";
  /** Last write or load error, for the health check. */
  readonly lastError?: { message: string; at: number };
  init(now: number): Promise<Loaded>;
  saveReport(r: CrowdReport): void;
  saveIncident(i: IncidentRecord): void;
  saveSubscription(s: Subscription): void;
  deleteSubscription(id: string): void;
  saveThread(subscriptionId: string, slug: string, state: ThreadState): void;
  saveMessage(m: AlertMessage): void;
  saveBaselines(rows: BaselineRow[]): void;
  prune(now: number): void;
  /** Wait for queued writes (tests, shutdown). */
  flush(): Promise<void>;
  close(): Promise<void>;
}

/** How much history is loaded back into memory on boot. */
export const LOAD_REPORTS_MS = 48 * HOUR;
const KEEP_REPORTS_MS = 90 * 24 * HOUR;
const KEEP_MESSAGES_MS = 30 * 24 * HOUR;
const KEEP_INCIDENTS_MS = 400 * 24 * HOUR;

export class MemoryPersistence implements Persistence {
  readonly kind = "memory" as const;
  readonly lastError = undefined;
  async init(): Promise<Loaded> {
    return { reports: [], incidents: [], subscriptions: [], threads: [], messages: [], baselines: [] };
  }
  saveReport(): void {}
  saveIncident(): void {}
  saveSubscription(): void {}
  deleteSubscription(): void {}
  saveThread(): void {}
  saveMessage(): void {}
  saveBaselines(): void {}
  prune(): void {}
  async flush(): Promise<void> {}
  async close(): Promise<void> {}
}

const SCHEMA = `
CREATE TABLE IF NOT EXISTS reports (
  id uuid PRIMARY KEY,
  service_slug text NOT NULL,
  created_at timestamptz NOT NULL,
  problem_type text NOT NULL,
  comment text,
  zip text NOT NULL,
  state text NOT NULL,
  cell_lat double precision NOT NULL,
  cell_lng double precision NOT NULL,
  weight real NOT NULL,
  device_hash text NOT NULL
);
CREATE INDEX IF NOT EXISTS reports_created_at ON reports (created_at);

CREATE TABLE IF NOT EXISTS incidents (
  slug text NOT NULL,
  area text NOT NULL,
  started_at timestamptz NOT NULL,
  ended_at timestamptz,
  peak text NOT NULL,
  PRIMARY KEY (slug, area, started_at)
);
CREATE INDEX IF NOT EXISTS incidents_started_at ON incidents (started_at);

CREATE TABLE IF NOT EXISTS subscriptions (
  id uuid PRIMARY KEY,
  data jsonb NOT NULL,
  created_at timestamptz NOT NULL
);

CREATE TABLE IF NOT EXISTS alert_threads (
  subscription_id uuid NOT NULL REFERENCES subscriptions (id) ON DELETE CASCADE,
  slug text NOT NULL,
  level text NOT NULL,
  opened_at timestamptz,
  PRIMARY KEY (subscription_id, slug)
);

CREATE TABLE IF NOT EXISTS alert_messages (
  id uuid PRIMARY KEY,
  subscription_id uuid NOT NULL REFERENCES subscriptions (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL,
  data jsonb NOT NULL
);
CREATE INDEX IF NOT EXISTS alert_messages_created_at ON alert_messages (created_at);

CREATE TABLE IF NOT EXISTS baselines (
  key text NOT NULL,
  how smallint NOT NULL,
  mean double precision NOT NULL,
  n integer NOT NULL,
  PRIMARY KEY (key, how)
);
`;

const ts = (ms: number) => new Date(ms);
const ms = (d: Date | null) => (d ? d.getTime() : undefined);

export class PgPersistence implements Persistence {
  readonly kind = "postgres" as const;
  lastError?: { message: string; at: number };
  private readonly pool: pg.Pool;
  /** Writes run one at a time, in order, off the request path. */
  private chain: Promise<void> = Promise.resolve();

  constructor(connectionString: string) {
    this.pool = new pg.Pool({ connectionString, max: 5 });
    this.pool.on("error", (e) => this.fail(e));
  }

  private fail(e: unknown): void {
    this.lastError = { message: e instanceof Error ? e.message : String(e), at: Date.now() };
    console.error("[db]", this.lastError.message);
  }

  private enqueue(sql: string, params: unknown[]): void {
    this.chain = this.chain.then(
      () => this.pool.query(sql, params).then(() => undefined),
    ).catch((e) => this.fail(e));
  }

  async init(now: number): Promise<Loaded> {
    await this.pool.query(SCHEMA);
    const since = ts(now - LOAD_REPORTS_MS);
    const [reports, incidents, subs, threads, messages, baselines] = await Promise.all([
      this.pool.query("SELECT * FROM reports WHERE created_at >= $1 ORDER BY created_at", [since]),
      this.pool.query("SELECT * FROM incidents WHERE ended_at IS NULL OR ended_at >= $1 ORDER BY started_at", [since]),
      this.pool.query("SELECT data FROM subscriptions"),
      this.pool.query("SELECT * FROM alert_threads"),
      this.pool.query("SELECT data FROM alert_messages ORDER BY created_at DESC LIMIT 1000"),
      this.pool.query("SELECT * FROM baselines"),
    ]);
    return {
      reports: reports.rows.map((r) => ({
        id: r.id,
        serviceSlug: r.service_slug,
        createdAt: r.created_at.getTime(),
        problemType: r.problem_type as ProblemType,
        comment: r.comment ?? undefined,
        zip: r.zip,
        state: r.state,
        cellLat: r.cell_lat,
        cellLng: r.cell_lng,
        weight: r.weight,
        deviceHash: r.device_hash,
      })),
      incidents: incidents.rows.map((r) => ({
        slug: r.slug, area: r.area, start: r.started_at.getTime(), end: ms(r.ended_at), peak: r.peak as StatusLevel,
      })),
      subscriptions: subs.rows.map((r) => r.data as Subscription),
      threads: threads.rows.map((r) => ({
        subscriptionId: r.subscription_id, slug: r.slug, state: { level: r.level as StatusLevel, openedAt: ms(r.opened_at) },
      })),
      messages: messages.rows.map((r) => r.data as AlertMessage).reverse(),
      baselines: baselines.rows.map((r) => ({ key: r.key, how: r.how, mean: r.mean, n: r.n })),
    };
  }

  saveReport(r: CrowdReport): void {
    this.enqueue(
      `INSERT INTO reports (id, service_slug, created_at, problem_type, comment, zip, state, cell_lat, cell_lng, weight, device_hash)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) ON CONFLICT (id) DO NOTHING`,
      [r.id, r.serviceSlug, ts(r.createdAt), r.problemType, r.comment ?? null, r.zip, r.state, r.cellLat, r.cellLng, r.weight, r.deviceHash],
    );
  }

  saveIncident(i: IncidentRecord): void {
    this.enqueue(
      `INSERT INTO incidents (slug, area, started_at, ended_at, peak) VALUES ($1,$2,$3,$4,$5)
       ON CONFLICT (slug, area, started_at) DO UPDATE SET ended_at = EXCLUDED.ended_at, peak = EXCLUDED.peak`,
      [i.slug, i.area, ts(i.start), i.end ? ts(i.end) : null, i.peak],
    );
  }

  saveSubscription(s: Subscription): void {
    this.enqueue(
      `INSERT INTO subscriptions (id, data, created_at) VALUES ($1,$2,$3) ON CONFLICT (id) DO UPDATE SET data = EXCLUDED.data`,
      [s.id, JSON.stringify(s), ts(s.createdAt)],
    );
  }

  deleteSubscription(id: string): void {
    this.enqueue("DELETE FROM subscriptions WHERE id = $1", [id]);
  }

  saveThread(subscriptionId: string, slug: string, state: ThreadState): void {
    this.enqueue(
      `INSERT INTO alert_threads (subscription_id, slug, level, opened_at) VALUES ($1,$2,$3,$4)
       ON CONFLICT (subscription_id, slug) DO UPDATE SET level = EXCLUDED.level, opened_at = EXCLUDED.opened_at`,
      [subscriptionId, slug, state.level, state.openedAt ? ts(state.openedAt) : null],
    );
  }

  saveMessage(m: AlertMessage): void {
    this.enqueue(
      "INSERT INTO alert_messages (id, subscription_id, created_at, data) VALUES ($1,$2,$3,$4) ON CONFLICT (id) DO NOTHING",
      [m.id, m.subscriptionId, ts(m.createdAt), JSON.stringify(m)],
    );
  }

  saveBaselines(rows: BaselineRow[]): void {
    if (!rows.length) return;
    // One statement per batch keeps a full save (a few thousand rows) quick.
    for (let i = 0; i < rows.length; i += 500) {
      const batch = rows.slice(i, i + 500);
      const values = batch.map((_, j) => `($${j * 4 + 1},$${j * 4 + 2},$${j * 4 + 3},$${j * 4 + 4})`).join(",");
      this.enqueue(
        `INSERT INTO baselines (key, how, mean, n) VALUES ${values}
         ON CONFLICT (key, how) DO UPDATE SET mean = EXCLUDED.mean, n = EXCLUDED.n`,
        batch.flatMap((r) => [r.key, r.how, r.mean, r.n]),
      );
    }
  }

  prune(now: number): void {
    this.enqueue("DELETE FROM reports WHERE created_at < $1", [ts(now - KEEP_REPORTS_MS)]);
    this.enqueue("DELETE FROM alert_messages WHERE created_at < $1", [ts(now - KEEP_MESSAGES_MS)]);
    this.enqueue("DELETE FROM incidents WHERE ended_at < $1", [ts(now - KEEP_INCIDENTS_MS)]);
  }

  async flush(): Promise<void> {
    await this.chain;
  }

  async close(): Promise<void> {
    await this.flush();
    await this.pool.end();
  }
}

export function persistenceFromEnv(env: Record<string, string | undefined>): Persistence {
  return env.DATABASE_URL ? new PgPersistence(env.DATABASE_URL) : new MemoryPersistence();
}
