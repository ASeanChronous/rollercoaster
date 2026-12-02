// Runtime configuration shared with clients (web and iOS), and a production
// readiness report so a missing setting is visible instead of silently degrading.

import type { Engine } from "./engine";
import type { Env } from "./sources/types";

const OSM_URL = "https://tile.openstreetmap.org/{z}/{x}/{y}.png";
const OSM_ATTRIBUTION = '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors';

/**
 * Map tiles for both apps (PRD §8 blocker H). Set MAP_TILE_URL and
 * MAP_TILE_ATTRIBUTION at runtime to a commercial provider with a key
 * restricted to your domain and app; changing them needs no rebuild.
 */
export function tileConfig(env: Env = process.env) {
  const url = env.MAP_TILE_URL || env.NEXT_PUBLIC_MAP_TILE_URL;
  return {
    url: url || OSM_URL,
    attribution: env.MAP_TILE_ATTRIBUTION || env.NEXT_PUBLIC_MAP_TILE_ATTRIBUTION || OSM_ATTRIBUTION,
    /** False while using OpenStreetMap's public servers, which forbid heavy use. */
    production: Boolean(url),
  };
}

export function clientConfig(engine: Engine, env: Env = process.env) {
  return {
    demo: engine.demo,
    tiles: tileConfig(env),
    push: engine.push.enabled ? { vapidPublicKey: env.VAPID_PUBLIC_KEY } : null,
    email: engine.email.kind !== "console",
  };
}

export interface Readiness {
  ok: boolean;
  checks: { name: string; ok: boolean; detail: string }[];
}

/** What still blocks a production launch, from settings alone. */
export function readiness(engine: Engine, env: Env = process.env): Readiness {
  const checks = [
    { name: "real data", ok: !engine.demo, detail: engine.demo ? "DEMO_MODE is on; outages shown are simulated." : "Demo mode off." },
    {
      name: "database",
      ok: engine.db.kind === "postgres" && !engine.db.lastError,
      detail:
        engine.db.kind === "memory"
          ? "No DATABASE_URL; data is lost on restart."
          : engine.db.lastError
            ? `Last database error: ${engine.db.lastError.message}`
            : "Postgres connected.",
    },
    {
      name: "email",
      ok: engine.email.kind !== "console",
      detail: engine.email.kind === "console" ? "No RESEND_API_KEY/EMAIL_FROM; emails are logged, not sent." : `Sending via ${engine.email.kind}.`,
    },
    { name: "web push", ok: engine.push.enabled, detail: engine.push.enabled ? "VAPID keys set." : "No VAPID keys; browser alerts only reach open tabs." },
    {
      name: "map tiles",
      ok: tileConfig(env).production,
      detail: tileConfig(env).production ? "Custom tile provider set." : "Using OpenStreetMap's public tiles, which forbid production traffic. Set MAP_TILE_URL.",
    },
    {
      name: "public URL",
      ok: Boolean(env.PUBLIC_URL) && !env.PUBLIC_URL!.includes("localhost"),
      detail: env.PUBLIC_URL ? `Links in emails point to ${env.PUBLIC_URL}.` : "No PUBLIC_URL; links in emails point to localhost.",
    },
  ];
  return { ok: checks.every((c) => c.ok), checks };
}
