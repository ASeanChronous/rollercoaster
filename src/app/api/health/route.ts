import { readiness } from "@/lib/config";
import { getEngine } from "@/lib/engine";
import { json } from "@/lib/http";

export const dynamic = "force-dynamic";

/**
 * Health check for the host. Fails (503) only if the engine can't start or has
 * stopped ticking, so a missing production setting doesn't take the site down;
 * those are listed under `readiness`.
 */
export async function GET() {
  let engine;
  try {
    engine = await getEngine();
  } catch (e) {
    return json({ ok: false, error: `Engine failed to start: ${e instanceof Error ? e.message : String(e)}` }, { status: 503 });
  }
  const ageSec = Math.round((Date.now() - engine.lastTickAt) / 1000);
  const healthy = ageSec < 5 * 60;
  return json(
    {
      ok: healthy,
      demo: engine.demo,
      lastTickSecondsAgo: ageSec,
      database: { kind: engine.db.kind, lastError: engine.db.lastError ?? null },
      deliveryErrors: engine.alerts.deliveryErrors.slice(0, 5),
      readiness: readiness(engine),
    },
    { status: healthy ? 200 : 503 },
  );
}
