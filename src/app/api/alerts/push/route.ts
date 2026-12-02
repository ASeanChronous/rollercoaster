import { getEngine } from "@/lib/engine";
import { error, json } from "@/lib/http";
import { parsePushTarget } from "@/lib/push";

export const dynamic = "force-dynamic";

/** Attach (PUT) or remove (DELETE) a browser push subscription. Requires the subscription's token. */
export async function PUT(req: Request) {
  const body = (await req.json().catch(() => ({}))) as { id?: unknown; token?: unknown; push?: unknown };
  const engine = await getEngine();
  if (!engine.push.enabled) return error("Push notifications aren't set up on this server.", 501);
  const push = parsePushTarget(body.push);
  if (!push) return error("Invalid push subscription.");
  return engine.alerts.setPush(String(body.id ?? ""), String(body.token ?? ""), push)
    ? json({ ok: true })
    : error("Subscription not found.", 404);
}

export async function DELETE(req: Request) {
  const p = new URL(req.url).searchParams;
  return (await getEngine()).alerts.setPush(p.get("id") ?? "", p.get("token") ?? "", undefined)
    ? json({ ok: true })
    : error("Subscription not found.", 404);
}
