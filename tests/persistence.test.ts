// Restart test against a real Postgres. Runs when TEST_DATABASE_URL is set,
// e.g. TEST_DATABASE_URL=postgres://rc:rc@127.0.0.1/rollercoaster_test npm test
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { ConsoleEmailTransport } from "@/lib/alerts";
import { Engine } from "@/lib/engine";
import { PgPersistence } from "@/lib/persistence";
import { HOUR, MINUTE } from "@/lib/time";

const url = process.env.TEST_DATABASE_URL;
const NOW = Date.now();

describe.skipIf(!url)("Postgres persistence survives a restart", () => {
  beforeAll(async () => {
    const c = new pg.Client({ connectionString: url });
    await c.connect();
    await c.query("DROP TABLE IF EXISTS alert_messages, alert_threads, subscriptions, reports, incidents, baselines CASCADE");
    await c.end();
  });

  let token = "";
  let subId = "";

  it("first run: records a report, an outage, a subscription and alert state", async () => {
    const db = new PgPersistence(url!);
    try {
      const engine = new Engine({ DEMO_MODE: "false" }, NOW - HOUR, { db, email: new ConsoleEmailTransport() });
      await engine.ready;

      // A real outage across the Dallas area (spread out, so it counts statewide too).
      const zips = ["75201", "75204", "75219", "75001", "75080", "76102", "75034", "75061"];
      for (let i = 0; i < 40; i++) {
        const r = engine.report({ serviceSlug: "spectrum", zip: zips[i % zips.length], problemType: "no_connection", deviceId: `d${i}`, ip: `10.0.${i}.1` }, NOW - 5 * MINUTE);
        expect(r.ok).toBe(true);
      }
      const created = engine.alerts.subscribe({ zip: "75201", serviceSlugs: ["spectrum"], minLevel: "possible", browser: true, email: "a@example.com" }, NOW);
      token = created.token;
      subId = created.sub.id;
      engine.alerts.confirmEmail(subId, created.sub.emailKey);

      await engine.tick(NOW);
      expect(engine.status("spectrum", { zip: "75201" }, NOW).level).not.toBe("ok");
      expect(engine.alerts.messagesFor(subId)).toHaveLength(1);
      expect(engine.history({ slug: "spectrum" }, NOW - HOUR).length).toBeGreaterThan(0);

    } finally {
      await db.close();
    }
    expect(db.lastError).toBeUndefined();
  }, 60_000);

  it("second run: everything is back, and the open alert isn't sent twice", async () => {
    const db = new PgPersistence(url!);
    try {
      const engine = new Engine({ DEMO_MODE: "false" }, NOW, { db, email: new ConsoleEmailTransport() });
      await engine.ready;

      expect(engine.windowSum("spectrum", { state: "TX" }, NOW, 60)).toBeCloseTo(40 * 0.6, 1);
      const sub = engine.alerts.get(subId, token);
      expect(sub?.emailConfirmed).toBe(true);
      expect(engine.alerts.messagesFor(subId)).toHaveLength(1);
      expect(engine.history({ slug: "spectrum" }, NOW - HOUR).some((i) => !i.end)).toBe(true);

      await engine.tick(NOW + MINUTE);
      // Still the same outage: the restored thread prevents a duplicate "opened" alert.
      expect(engine.alerts.messagesFor(subId)).toHaveLength(1);

      expect(engine.alerts.unsubscribe(subId, token)).toBe(true);
    } finally {
      await db.close();
    }
  }, 60_000);

  afterAll(async () => {
    const c = new pg.Client({ connectionString: url });
    await c.connect();
    const { rows } = await c.query("SELECT count(*)::int AS n FROM subscriptions");
    await c.end();
    expect(rows[0].n).toBe(0); // unsubscribe deleted it, and cascaded its threads and messages
  });
});
