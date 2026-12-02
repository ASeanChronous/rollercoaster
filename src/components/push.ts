"use client";

// Browser push setup. Returns the subscription to send to the server, or null
// when push isn't available (unsupported browser, permission denied, or the
// server has no VAPID keys configured).

function urlBase64ToUint8Array(base64: string): Uint8Array {
  const padded = (base64 + "=".repeat((4 - (base64.length % 4)) % 4)).replace(/-/g, "+").replace(/_/g, "/");
  const raw = atob(padded);
  return Uint8Array.from(raw, (c) => c.charCodeAt(0));
}

export async function subscribeToPush(vapidPublicKey: string | undefined): Promise<PushSubscriptionJSON | null> {
  if (!vapidPublicKey || typeof window === "undefined" || !("serviceWorker" in navigator) || !("PushManager" in window)) return null;
  try {
    const permission = Notification.permission === "default" ? await Notification.requestPermission() : Notification.permission;
    if (permission !== "granted") return null;
    const reg = await navigator.serviceWorker.register("/sw.js");
    await navigator.serviceWorker.ready;
    const existing = await reg.pushManager.getSubscription();
    const sub =
      existing ??
      (await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: urlBase64ToUint8Array(vapidPublicKey) as BufferSource }));
    return sub.toJSON();
  } catch {
    return null;
  }
}
