// Web push (PRD §6.6): alerts reach a browser even when no Rollercoaster tab
// is open. Needs VAPID keys: generate once with `npx web-push generate-vapid-keys`
// and set VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY and VAPID_SUBJECT (mailto: or https: URL).

import webpush from "web-push";
import { NO_PUSH, type PushSender, type PushTarget } from "./alerts";
import type { Env } from "./sources/types";

export class WebPushSender implements PushSender {
  readonly enabled = true;
  constructor(
    private readonly vapid: { publicKey: string; privateKey: string; subject: string },
    private readonly lib: Pick<typeof webpush, "sendNotification"> = webpush,
  ) {}

  async send(target: PushTarget, payload: { title: string; body: string; url: string }): Promise<"ok" | "gone"> {
    try {
      await this.lib.sendNotification(target, JSON.stringify(payload), {
        vapidDetails: this.vapid,
        TTL: 60 * 60, // an outage alert older than an hour isn't worth delivering
        urgency: "high",
      });
      return "ok";
    } catch (e) {
      const status = (e as { statusCode?: number }).statusCode;
      if (status === 404 || status === 410) return "gone";
      throw e;
    }
  }
}

export function pushFromEnv(env: Env): PushSender {
  const { VAPID_PUBLIC_KEY: publicKey, VAPID_PRIVATE_KEY: privateKey, VAPID_SUBJECT: subject } = env;
  return publicKey && privateKey && subject ? new WebPushSender({ publicKey, privateKey, subject }) : NO_PUSH;
}

/** Accept only a well-formed push subscription from a client. */
export function parsePushTarget(v: unknown): PushTarget | undefined {
  const o = v as { endpoint?: unknown; keys?: { p256dh?: unknown; auth?: unknown } } | null;
  if (!o || typeof o.endpoint !== "string" || !o.endpoint.startsWith("https://") || o.endpoint.length > 2048) return undefined;
  if (typeof o.keys?.p256dh !== "string" || typeof o.keys?.auth !== "string") return undefined;
  if (o.keys.p256dh.length > 200 || o.keys.auth.length > 100) return undefined;
  return { endpoint: o.endpoint, keys: { p256dh: o.keys.p256dh, auth: o.keys.auth } };
}
