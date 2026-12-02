import { describe, expect, it, vi } from "vitest";
import {
  AlertManager,
  ConsoleEmailTransport,
  hashToken,
  ResendEmailTransport,
  type AlertHooks,
  type PushSender,
  type PushTarget,
  type Subscription,
} from "@/lib/alerts";
import { parsePushTarget, WebPushSender } from "@/lib/push";
import type { StatusResult } from "@/lib/types";

const NOW = 1_800_000_000_000;
const target: PushTarget = { endpoint: "https://push.example/abc", keys: { p256dh: "p", auth: "a" } };

const status = (level: StatusResult["level"]): StatusResult => ({
  level, confidence: 0.9, current: 20, baseline: 2, ratio: 10, reasons: ["Reports are 10× normal."], sourcesReporting: [], sourcesTotal: 1,
});

function setup(push: PushSender = { enabled: true, send: vi.fn(async () => "ok" as const) }) {
  const email = new ConsoleEmailTransport();
  const saved: Subscription[] = [];
  const hooks: AlertHooks = {
    onSubscriptionSaved: (s) => saved.push(structuredClone(s)),
    onSubscriptionDeleted: vi.fn(),
    onThread: vi.fn(),
    onMessage: vi.fn(),
    onLive: vi.fn(),
  };
  const alerts = new AlertManager(email, push, "https://rc.example", hooks);
  return { email, alerts, hooks, saved, push };
}

const flush = () => new Promise((r) => setTimeout(r, 0));

describe("alert subscriptions", () => {
  it("stores only a hash of the management token", () => {
    const { alerts, saved } = setup();
    const { sub, token } = alerts.subscribe({ zip: "75201", serviceSlugs: ["spectrum"], minLevel: "possible", browser: true }, NOW);
    expect(saved[0].tokenHash).toBe(hashToken(token));
    expect(JSON.stringify(saved[0])).not.toContain(token);
    expect(alerts.get(sub.id, token)).toBeDefined();
    expect(alerts.get(sub.id, "nope")).toBeUndefined();
  });

  it("emails alerts only after the address is confirmed, with working unsubscribe links", async () => {
    const { alerts, email } = setup();
    const { sub } = alerts.subscribe({ zip: "75201", serviceSlugs: ["spectrum"], minLevel: "possible", browser: false, email: "a@example.com" }, NOW);
    await flush();
    const confirm = email.outbox[0];
    expect(confirm.text).toContain(`https://rc.example/alerts/confirm?id=${sub.id}&k=${sub.emailKey}`);

    alerts.evaluate(NOW, () => status("problems"));
    await flush();
    expect(email.outbox).toHaveLength(1); // unconfirmed: no alert email

    expect(alerts.confirmEmail(sub.id, "wrong")).toBe(false);
    expect(alerts.confirmEmail(sub.id, sub.emailKey)).toBe(true);
    alerts.evaluate(NOW + 60_000, () => status("ok"));
    await flush();
    const alert = email.outbox[1];
    expect(alert.subject).toContain("back to normal");
    expect(alert.text).toContain("https://rc.example/alerts/unsubscribe?id=");
    expect(alert.headers?.["List-Unsubscribe"]).toBe(`<https://rc.example/api/alerts/unsubscribe?id=${sub.id}&k=${sub.emailKey}>`);
    expect(alert.headers?.["List-Unsubscribe-Post"]).toBe("List-Unsubscribe=One-Click");
  });

  it("one-click unsubscribe removes email, and the whole subscription when nothing else is left", () => {
    const { alerts, hooks } = setup();
    const a = alerts.subscribe({ zip: "75201", serviceSlugs: ["spectrum"], minLevel: "possible", browser: true, email: "a@example.com" }, NOW);
    expect(alerts.unsubscribeEmail(a.sub.id, a.sub.emailKey)).toBe(true);
    expect(alerts.get(a.sub.id, a.token)?.email).toBeUndefined();

    const b = alerts.subscribe({ zip: "75201", serviceSlugs: ["spectrum"], minLevel: "possible", browser: false, email: "b@example.com" }, NOW);
    expect(alerts.unsubscribeEmail(b.sub.id, b.sub.emailKey)).toBe(true);
    expect(alerts.get(b.sub.id, b.token)).toBeUndefined();
    expect(hooks.onSubscriptionDeleted).toHaveBeenCalledWith(b.sub.id);
  });

  it("sends web push, and forgets a push subscription the browser revoked", async () => {
    const send = vi.fn(async () => "gone" as const);
    const { alerts, saved } = setup({ enabled: true, send });
    const { sub, token } = alerts.subscribe({ zip: "75201", serviceSlugs: ["spectrum"], minLevel: "possible", browser: false, push: target }, NOW);
    alerts.evaluate(NOW, () => status("problems"));
    await flush();
    expect(send).toHaveBeenCalledWith(target, expect.objectContaining({ url: "https://rc.example/status/spectrum?zip=75201" }));
    expect(alerts.get(sub.id, token)?.push).toBeUndefined();
    expect(saved.at(-1)?.push).toBeUndefined();
  });

  it("records delivery failures for the health check instead of throwing", async () => {
    const { alerts } = setup({ enabled: true, send: async () => { throw new Error("push service down"); } });
    alerts.subscribe({ zip: "75201", serviceSlugs: ["spectrum"], minLevel: "possible", browser: false, push: target }, NOW);
    alerts.evaluate(NOW, () => status("problems"));
    await flush();
    expect(alerts.deliveryErrors[0]).toMatchObject({ channel: "push", error: "push service down" });
  });

  it("persists thread changes only when they change", () => {
    const { alerts, hooks } = setup();
    alerts.subscribe({ zip: "75201", serviceSlugs: ["spectrum"], minLevel: "possible", browser: true }, NOW);
    alerts.evaluate(NOW, () => status("problems"));
    alerts.evaluate(NOW + 60_000, () => status("problems"));
    expect(hooks.onThread).toHaveBeenCalledTimes(1);
  });
});

describe("transports", () => {
  it("sends email through Resend's API with unsubscribe headers", async () => {
    const fetchImpl = vi.fn(async () => new Response("{}", { status: 200 }));
    await new ResendEmailTransport("re_test", "Rollercoaster <alerts@rc.example>", fetchImpl as unknown as typeof fetch).send({
      to: "a@example.com", subject: "S", text: "T", headers: { "List-Unsubscribe": "<x>" },
    });
    const [url, init] = fetchImpl.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe("https://api.resend.com/emails");
    expect((init.headers as Record<string, string>).Authorization).toBe("Bearer re_test");
    expect(JSON.parse(init.body as string)).toMatchObject({ from: "Rollercoaster <alerts@rc.example>", to: ["a@example.com"], headers: { "List-Unsubscribe": "<x>" } });
  });

  it("surfaces Resend errors", async () => {
    const fetchImpl = vi.fn(async () => new Response("bad key", { status: 401 }));
    await expect(new ResendEmailTransport("x", "y", fetchImpl as unknown as typeof fetch).send({ to: "a@b.c", subject: "s", text: "t" })).rejects.toThrow("401");
  });

  it("maps a revoked push endpoint to 'gone'", async () => {
    const lib = { sendNotification: vi.fn(async () => { throw Object.assign(new Error("Gone"), { statusCode: 410 }); }) };
    const sender = new WebPushSender({ publicKey: "pk", privateKey: "sk", subject: "mailto:a@b.c" }, lib as never);
    expect(await sender.send(target, { title: "t", body: "b", url: "u" })).toBe("gone");
  });

  it("accepts only well-formed https push subscriptions", () => {
    expect(parsePushTarget(target)).toEqual(target);
    expect(parsePushTarget({ ...target, endpoint: "http://insecure" })).toBeUndefined();
    expect(parsePushTarget({ endpoint: "https://x" })).toBeUndefined();
    expect(parsePushTarget(null)).toBeUndefined();
  });
});
