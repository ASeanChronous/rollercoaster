import { Suspense } from "react";
import { EmailLinkAction } from "@/components/EmailLinkAction";

export const metadata = { title: "Stop email alerts" };

export default function UnsubscribePage() {
  return (
    <Suspense>
      <EmailLinkAction
        endpoint="/api/alerts/unsubscribe"
        title="Stop email alerts"
        explain="Stop sending Rollercoaster outage alerts to this email address."
        button="Stop emails"
        done="Done. You won't get any more alert emails for this subscription."
      />
    </Suspense>
  );
}
