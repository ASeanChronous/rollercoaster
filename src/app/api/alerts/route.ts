import { hashId } from "@/lib/abuse";
import { getEngine } from "@/lib/engine";
import { lookupZip } from "@/lib/geo";
import { clientIp, error, json } from "@/lib/http";
import { parsePushTarget } from "@/lib/push";
import { getService } from "@/lib/services";
import { HOUR } from "@/lib/time";

export const dynamic = "force-dynamic";

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const MAX_SERVICES = 25;

/** Confirmation emails go to addresses we can't yet trust, so cap how often they're sent. */
const LIMITS = { perNetworkPerHour: 5, perAddressPerDay: 3 };
const recent = new Map<string, number[]>();
function overLimit(key: string, windowMs: number, max: number, now: number): boolean {
  const hits = (recent.get(key) ?? []).filter((t) => t > now - windowMs);
  if (hits.length >= max) {
    recent.set(key, hits);
    return true;
  }
  hits.push(now);
  recent.set(key, hits);
  return false;
}

/** Create an alert subscription for a ZIP and a list of services. */
export async function POST(req: Request) {
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return error("Invalid JSON.");
  }
  const zip = typeof body.zip === "string" ? body.zip.trim() : "";
  if (!lookupZip(zip)) return error("Enter a valid US ZIP code.");
  const services = Array.isArray(body.services) ? body.services.filter((s): s is string => typeof s === "string" && Boolean(getService(s))) : [];
  if (!services.length) return error("Choose at least one service.");
  if (services.length > MAX_SERVICES) return error(`Choose up to ${MAX_SERVICES} services.`);
  const email = typeof body.email === "string" && body.email.trim() ? body.email.trim().toLowerCase() : undefined;
  if (email && (!EMAIL.test(email) || email.length > 254)) return error("Enter a valid email address.");
  const push = body.push === undefined ? undefined : parsePushTarget(body.push);
  if (body.push !== undefined && !push) return error("Invalid push subscription.");
  const browser = body.browser !== false;
  if (!email && !browser && !push) return error("Choose at least one way to be notified.");
  const minLevel = body.minLevel === "problems" ? "problems" : "possible";

  const now = Date.now();
  if (email) {
    if (overLimit(`net:${hashId(clientIp(req))}`, HOUR, LIMITS.perNetworkPerHour, now)) {
      return error("Too many email sign-ups from this network. Try again later.", 429);
    }
    if (overLimit(`addr:${hashId(email)}`, 24 * HOUR, LIMITS.perAddressPerDay, now)) {
      return error("We've already sent several confirmation emails to this address today. Check your inbox and spam folder.", 429);
    }
  }

  const { sub, token } = (await getEngine()).alerts.subscribe({ zip, serviceSlugs: [...new Set(services)], email, browser, minLevel, push }, now);
  return json(
    {
      id: sub.id, token, zip: sub.zip, services: sub.serviceSlugs, minLevel: sub.minLevel, email: sub.email,
      emailConfirmed: sub.emailConfirmed, browser: sub.browser, push: Boolean(sub.push),
    },
    { status: 201 },
  );
}

/** Read a subscription and its recent alerts. Requires the token returned at creation. */
export async function GET(req: Request) {
  const p = new URL(req.url).searchParams;
  const engine = await getEngine();
  const sub = engine.alerts.get(p.get("id") ?? "", p.get("token") ?? "");
  if (!sub) return error("Subscription not found.", 404);
  return json({
    id: sub.id, zip: sub.zip, services: sub.serviceSlugs, minLevel: sub.minLevel, email: sub.email,
    emailConfirmed: sub.emailConfirmed, browser: sub.browser, push: Boolean(sub.push),
    messages: engine.alerts.messagesFor(sub.id).slice(-50).reverse(),
  });
}

export async function DELETE(req: Request) {
  const p = new URL(req.url).searchParams;
  const ok = (await getEngine()).alerts.unsubscribe(p.get("id") ?? "", p.get("token") ?? "");
  return ok ? json({ ok: true }) : error("Subscription not found.", 404);
}
