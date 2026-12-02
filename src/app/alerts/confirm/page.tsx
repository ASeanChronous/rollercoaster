import { Suspense } from "react";
import { EmailLinkAction } from "@/components/EmailLinkAction";

export const metadata = { title: "Confirm email alerts" };

export default function ConfirmPage() {
  return (
    <Suspense>
      <EmailLinkAction
        endpoint="/api/alerts/confirm"
        title="Confirm email alerts"
        explain="Confirm this address to start getting Rollercoaster outage alerts by email."
        button="Confirm my email"
        done="Confirmed. You'll get an email when a service you chose has problems near you, and again when it's fixed."
      />
    </Suspense>
  );
}
