import { getEngine } from "@/lib/engine";
import { getState, lookupZip } from "@/lib/geo";
import { error, json, scopeFrom } from "@/lib/http";
import { getService } from "@/lib/services";
import { HOUR } from "@/lib/time";
import type { Category } from "@/lib/types";

export const dynamic = "force-dynamic";

/** Categories people pay a monthly bill for, and so can claim a credit on. */
const BILLED: Category[] = ["isp", "mobile", "tv"];

/**
 * Outages Rollercoaster recorded for billed providers in a ZIP's state or
 * nationwide, newest first. Feeds the bill credit claimer, so it returns only
 * what the engine actually observed.
 */
export async function GET(req: Request) {
  const scope = scopeFrom(new URL(req.url).searchParams);
  if (typeof scope === "string") return error(scope);
  const state = scope.zip ? lookupZip(scope.zip)?.state : scope.state;
  if (!state || !getState(state)) return error("Pass a zip or state.");

  const now = Date.now();
  const incidents = (await getEngine())
    .history({}, now - 48 * HOUR)
    .filter((i) => i.area === state || i.area === "US")
    .flatMap((i) => {
      const service = getService(i.slug);
      if (!service || !BILLED.includes(service.category)) return [];
      return [{
        slug: i.slug,
        name: service.name,
        category: service.category,
        area: i.area,
        areaName: i.area === "US" ? "Nationwide" : getState(i.area)!.name,
        start: i.start,
        end: i.end ?? null,
        peak: i.peak,
      }];
    })
    .slice(0, 30);

  return json({ state, incidents });
}
