// Personalized alerts (PRD §6.6). One alert thread per incident: an opening
// alert, an escalation update if it gets worse, and a "resolved" notice with
// the outage duration (which the credit helper can use later).
//
// Channels: an open browser tab (server-sent events), web push (works with the
// tab closed), and email (only after the address is confirmed).

import { createHash, randomBytes, randomUUID, timingSafeEqual } from "node:crypto";
import { levelAtLeast } from "./detection";
import { getService } from "./services";
import { STATUS_LABEL, type StatusLevel, type StatusResult } from "./types";

/** A browser push subscription, as PushSubscription.toJSON() returns it. */
export interface PushTarget {
  endpoint: string;
  keys: { p256dh: string; auth: string };
}

export interface Subscription {
  id: string;
  /** SHA-256 of the secret the subscriber's device keeps to manage it. */
  tokenHash: string;
  /** Low-privilege secret in email links: confirm the address, or unsubscribe. */
  emailKey: string;
  email?: string;
  emailConfirmed: boolean;
  zip: string;
  serviceSlugs: string[];
  minLevel: Exclude<StatusLevel, "ok">;
  /** Deliver to the browser while a Rollercoaster tab is open. */
  browser: boolean;
  push?: PushTarget;
  createdAt: number;
}

export type AlertKind = "opened" | "escalated" | "resolved";

export interface AlertMessage {
  id: string;
  subscriptionId: string;
  kind: AlertKind;
  serviceSlug: string;
  zip: string;
  level: StatusLevel;
  title: string;
  body: string;
  createdAt: number;
  durationMs?: number;
}

export interface ThreadState {
  level: StatusLevel;
  openedAt?: number;
}

// ---------------------------------------------------------------------------
// Delivery transports

export interface Email {
  to: string;
  subject: string;
  text: string;
  /** e.g. List-Unsubscribe headers. */
  headers?: Record<string, string>;
}

export interface EmailTransport {
  readonly kind: string;
  send(email: Email): Promise<void>;
}

/** Development transport: logs and keeps an outbox. Nothing is sent. */
export class ConsoleEmailTransport implements EmailTransport {
  readonly kind = "console";
  readonly outbox: (Email & { at: number })[] = [];
  async send(email: Email): Promise<void> {
    this.outbox.push({ ...email, at: Date.now() });
    if (this.outbox.length > 200) this.outbox.shift();
    console.log(`[email] (not sent: no email provider configured) to=${email.to} subject="${email.subject}"`);
    // In development, print the body so confirm/unsubscribe links can be followed.
    if (process.env.NODE_ENV !== "production") console.log(email.text);
  }
}

/** Sends through Resend (resend.com). Set RESEND_API_KEY and EMAIL_FROM. */
export class ResendEmailTransport implements EmailTransport {
  readonly kind = "resend";
  constructor(
    private readonly apiKey: string,
    private readonly from: string,
    private readonly fetchImpl: typeof fetch = fetch,
  ) {}

  async send(email: Email): Promise<void> {
    const res = await this.fetchImpl("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${this.apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from: this.from, to: [email.to], subject: email.subject, text: email.text, headers: email.headers }),
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) throw new Error(`Resend returned ${res.status}: ${(await res.text()).slice(0, 200)}`);
  }
}

export interface PushSender {
  readonly enabled: boolean;
  /** Resolves "gone" when the browser has dropped the subscription. */
  send(target: PushTarget, payload: { title: string; body: string; url: string }): Promise<"ok" | "gone">;
}

export const NO_PUSH: PushSender = { enabled: false, send: async () => "ok" };

// ---------------------------------------------------------------------------

export interface AlertHooks {
  onSubscriptionSaved(s: Subscription): void;
  onSubscriptionDeleted(id: string): void;
  onThread(subscriptionId: string, slug: string, state: ThreadState): void;
  onMessage(m: AlertMessage): void;
  /** Live delivery to open browser tabs. */
  onLive(m: AlertMessage): void;
}

const NO_HOOKS: AlertHooks = {
  onSubscriptionSaved() {},
  onSubscriptionDeleted() {},
  onThread() {},
  onMessage() {},
  onLive() {},
};

export function hashToken(token: string): string {
  return createHash("sha256").update(`rollercoaster-sub:${token}`).digest("hex");
}

function sameSecret(a: string, b: string): boolean {
  const x = Buffer.from(a);
  const y = Buffer.from(b);
  return x.length === y.length && timingSafeEqual(x, y);
}

export class AlertManager {
  private readonly subs = new Map<string, Subscription>();
  private readonly threads = new Map<string, ThreadState>();
  readonly recent: AlertMessage[] = [];
  /** Recent delivery failures, for the health check. */
  deliveryErrors: { channel: string; error: string; at: number }[] = [];

  constructor(
    private readonly email: EmailTransport,
    private readonly push: PushSender = NO_PUSH,
    private readonly publicUrl = "http://localhost:3000",
    private readonly hooks: AlertHooks = NO_HOOKS,
  ) {}

  /** Restore saved state on boot (no hooks fire). */
  restore(subs: Subscription[], threads: { subscriptionId: string; slug: string; state: ThreadState }[], messages: AlertMessage[]): void {
    for (const s of subs) this.subs.set(s.id, s);
    for (const t of threads) if (this.subs.has(t.subscriptionId)) this.threads.set(`${t.subscriptionId}|${t.slug}`, t.state);
    this.recent.push(...messages.filter((m) => this.subs.has(m.subscriptionId)).slice(-1000));
  }

  /** Create a subscription. The returned token is shown once and never stored. */
  subscribe(
    input: Pick<Subscription, "zip" | "serviceSlugs" | "minLevel" | "browser"> & { email?: string; push?: PushTarget },
    now: number,
  ): { sub: Subscription; token: string } {
    const token = randomBytes(24).toString("base64url");
    const sub: Subscription = {
      id: randomUUID(),
      tokenHash: hashToken(token),
      emailKey: randomBytes(18).toString("base64url"),
      email: input.email,
      emailConfirmed: false,
      zip: input.zip,
      serviceSlugs: input.serviceSlugs,
      minLevel: input.minLevel,
      browser: input.browser,
      push: input.push,
      createdAt: now,
    };
    this.subs.set(sub.id, sub);
    this.hooks.onSubscriptionSaved(sub);
    if (sub.email) this.sendConfirmation(sub);
    return { sub, token };
  }

  get(id: string, token: string): Subscription | undefined {
    const s = this.subs.get(id);
    return s && sameSecret(s.tokenHash, hashToken(token)) ? s : undefined;
  }

  private byEmailKey(id: string, key: string): Subscription | undefined {
    const s = this.subs.get(id);
    return s && sameSecret(s.emailKey, key) ? s : undefined;
  }

  unsubscribe(id: string, token: string): boolean {
    if (!this.get(id, token)) return false;
    this.remove(id);
    return true;
  }

  private remove(id: string): void {
    this.subs.delete(id);
    for (const k of this.threads.keys()) if (k.startsWith(`${id}|`)) this.threads.delete(k);
    this.hooks.onSubscriptionDeleted(id);
  }

  /** From the link in the confirmation email. */
  confirmEmail(id: string, key: string): boolean {
    const s = this.byEmailKey(id, key);
    if (!s?.email) return false;
    if (!s.emailConfirmed) {
      s.emailConfirmed = true;
      this.hooks.onSubscriptionSaved(s);
    }
    return true;
  }

  /** From the unsubscribe link in any alert email: stops email; removes the subscription if nothing else is left. */
  unsubscribeEmail(id: string, key: string): boolean {
    const s = this.byEmailKey(id, key);
    if (!s) return false;
    s.email = undefined;
    s.emailConfirmed = false;
    if (!s.browser && !s.push) this.remove(id);
    else this.hooks.onSubscriptionSaved(s);
    return true;
  }

  setPush(id: string, token: string, push: PushTarget | undefined): boolean {
    const s = this.get(id, token);
    if (!s) return false;
    s.push = push;
    this.hooks.onSubscriptionSaved(s);
    return true;
  }

  count(): number {
    return this.subs.size;
  }

  messagesFor(id: string): AlertMessage[] {
    return this.recent.filter((m) => m.subscriptionId === id);
  }

  /** Compare each subscription's current status to its last notified state. */
  evaluate(now: number, statusAt: (slug: string, zip: string) => StatusResult): AlertMessage[] {
    const sent: AlertMessage[] = [];
    for (const sub of this.subs.values()) {
      for (const slug of sub.serviceSlugs) {
        const key = `${sub.id}|${slug}`;
        const prev = this.threads.get(key) ?? { level: "ok" as StatusLevel };
        const status = statusAt(slug, sub.zip);
        const qualifies = levelAtLeast(status.level, sub.minLevel);
        let kind: AlertKind | undefined;
        if (!prev.openedAt && qualifies) kind = "opened";
        else if (prev.openedAt && status.level === "problems" && prev.level === "possible") kind = "escalated";
        else if (prev.openedAt && status.level === "ok") kind = "resolved";

        if (kind) {
          const msg = this.compose(sub, slug, kind, status, now, prev.openedAt);
          sent.push(msg);
          this.deliver(sub, msg);
        }
        const openedAt = kind === "resolved" ? undefined : (prev.openedAt ?? (kind === "opened" ? now : undefined));
        const next = { level: status.level, openedAt };
        this.threads.set(key, next);
        if (next.level !== prev.level || next.openedAt !== prev.openedAt) this.hooks.onThread(sub.id, slug, next);
      }
    }
    return sent;
  }

  private compose(sub: Subscription, slug: string, kind: AlertKind, status: StatusResult, now: number, openedAt?: number): AlertMessage {
    const name = getService(slug)?.name ?? slug;
    const durationMs = kind === "resolved" && openedAt ? now - openedAt : undefined;
    const title =
      kind === "resolved"
        ? `${name} is back to normal near ${sub.zip}`
        : `${name}: ${STATUS_LABEL[status.level]} near ${sub.zip}`;
    const lines =
      kind === "resolved"
        ? [`Reports have returned to normal.${durationMs ? ` The problem lasted about ${formatDuration(durationMs)}.` : ""}`]
        : [
            status.reasons[0] ?? "",
            status.officialMessage ? `Provider update: ${status.officialMessage}` : "",
            status.etaAt ? `Estimated fix: ${new Date(status.etaAt).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" })}` : "",
          ];
    return {
      id: randomUUID(), subscriptionId: sub.id, kind, serviceSlug: slug, zip: sub.zip, level: status.level,
      title, body: lines.filter(Boolean).join(" "), createdAt: now, durationMs,
    };
  }

  private link(path: string, sub: Subscription): string {
    return `${this.publicUrl}${path}?id=${sub.id}&k=${sub.emailKey}`;
  }

  private fail(channel: string, e: unknown): void {
    const error = e instanceof Error ? e.message : String(e);
    this.deliveryErrors = [{ channel, error, at: Date.now() }, ...this.deliveryErrors].slice(0, 20);
    console.error(`[alerts] ${channel} delivery failed: ${error}`);
  }

  private sendConfirmation(sub: Subscription): void {
    this.email
      .send({
        to: sub.email!,
        subject: "Confirm your Rollercoaster outage alerts",
        text:
          `Someone (hopefully you) asked Rollercoaster to email outage alerts for ${sub.serviceSlugs.length} service(s) near ${sub.zip}.\n\n` +
          `Confirm to start receiving them:\n${this.link("/alerts/confirm", sub)}\n\n` +
          `If this wasn't you, ignore this email and nothing will be sent.`,
      })
      .catch((e) => this.fail("email", e));
  }

  private deliver(sub: Subscription, msg: AlertMessage): void {
    this.recent.push(msg);
    if (this.recent.length > 1000) this.recent.shift();
    this.hooks.onMessage(msg);
    if (sub.browser) this.hooks.onLive(msg);

    if (sub.push && this.push.enabled) {
      const target = sub.push;
      this.push
        .send(target, { title: msg.title, body: msg.body, url: `${this.publicUrl}/status/${msg.serviceSlug}?zip=${msg.zip}` })
        .then((result) => {
          // The browser revoked this subscription; stop sending to it.
          if (result === "gone" && sub.push === target) {
            sub.push = undefined;
            this.hooks.onSubscriptionSaved(sub);
          }
        })
        .catch((e) => this.fail("push", e));
    }

    if (sub.email && sub.emailConfirmed) {
      const unsubscribe = this.link("/alerts/unsubscribe", sub);
      this.email
        .send({
          to: sub.email,
          subject: msg.title,
          text: `${msg.body}\n\nDetails: ${this.publicUrl}/status/${msg.serviceSlug}?zip=${msg.zip}\n\nStop these emails: ${unsubscribe}`,
          headers: {
            // One-click unsubscribe (RFC 8058): mail clients POST to this URL.
            "List-Unsubscribe": `<${this.link("/api/alerts/unsubscribe", sub)}>`,
            "List-Unsubscribe-Post": "List-Unsubscribe=One-Click",
          },
        })
        .catch((e) => this.fail("email", e));
    }
  }
}

export function formatDuration(ms: number): string {
  const min = Math.round(ms / 60_000);
  if (min < 60) return `${min} min`;
  const h = Math.floor(min / 60);
  const m = min % 60;
  return m ? `${h} hr ${m} min` : `${h} hr`;
}
