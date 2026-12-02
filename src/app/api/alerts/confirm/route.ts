import { getEngine } from "@/lib/engine";
import { error, json } from "@/lib/http";

export const dynamic = "force-dynamic";

/**
 * Confirm an email address from the link in the confirmation email. The link
 * opens a page that calls this with POST, so link scanners that only GET
 * can't confirm an address on someone's behalf.
 */
export async function POST(req: Request) {
  const body = (await req.json().catch(() => ({}))) as { id?: unknown; k?: unknown };
  const ok = (await getEngine()).alerts.confirmEmail(String(body.id ?? ""), String(body.k ?? ""));
  return ok ? json({ ok: true }) : error("This confirmation link isn't valid anymore.", 404);
}
