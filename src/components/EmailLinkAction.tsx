"use client";

// Landing page for links in alert emails. The action runs from a button the
// person clicks (a POST), so email link scanners that open every URL can't
// confirm or unsubscribe on someone's behalf.

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { useState } from "react";

export function EmailLinkAction({ endpoint, title, explain, button, done }: { endpoint: string; title: string; explain: string; button: string; done: string }) {
  const params = useSearchParams();
  const id = params.get("id") ?? "";
  const k = params.get("k") ?? "";
  const [state, setState] = useState<"idle" | "busy" | "done" | "error">("idle");
  const [message, setMessage] = useState("");

  const run = async () => {
    setState("busy");
    try {
      const r = await fetch(endpoint, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ id, k }) });
      const body = await r.json();
      if (!r.ok) throw new Error(body.error);
      setState("done");
    } catch (e) {
      setMessage((e as Error).message || "Something went wrong.");
      setState("error");
    }
  };

  return (
    <div className="card stack" style={{ maxWidth: 520, margin: "24px auto" }}>
      <h1>{title}</h1>
      {!id || !k ? (
        <p className="error">This link is incomplete. Open it straight from the email.</p>
      ) : state === "done" ? (
        <p className="success">{done}</p>
      ) : (
        <>
          <p className="muted">{explain}</p>
          {state === "error" && <p className="error">{message}</p>}
          <div>
            <button className="btn btn-primary" onClick={run} disabled={state === "busy"}>
              {button}
            </button>
          </div>
        </>
      )}
      <p className="small">
        <Link href="/alerts">Manage alerts</Link>
      </p>
    </div>
  );
}
