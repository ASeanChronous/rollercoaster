import { getEngine } from "@/lib/engine";
import { error, json } from "@/lib/http";

export const dynamic = "force-dynamic";

/**
 * Stop alert emails. Called by the unsubscribe page (JSON body) and by mail
 * clients' one-click unsubscribe (RFC 8058), which POSTs to the URL in the
 * List-Unsubscribe header with id and k in the query string.
 */
export async function POST(req: Request) {
  const q = new URL(req.url).searchParams;
  let id = q.get("id") ?? "";
  let k = q.get("k") ?? "";
  if (!id || !k) {
    const body = (await req.json().catch(() => ({}))) as { id?: unknown; k?: unknown };
    id = String(body.id ?? "");
    k = String(body.k ?? "");
  }
  const ok = (await getEngine()).alerts.unsubscribeEmail(id, k);
  return ok ? json({ ok: true }) : error("This unsubscribe link isn't valid anymore. You may already be unsubscribed.", 404);
}
