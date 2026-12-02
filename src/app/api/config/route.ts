import { clientConfig } from "@/lib/config";
import { getEngine } from "@/lib/engine";
import { json } from "@/lib/http";

export const dynamic = "force-dynamic";

/** Settings the web and iOS apps need at runtime: map tiles, push key, demo flag. */
export async function GET() {
  return json(clientConfig(await getEngine()));
}
