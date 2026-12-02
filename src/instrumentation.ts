// Runs once when the server starts. Starting the engine here means saved data
// is loaded, statuses computed and alerts evaluated from boot, not from the
// first visitor. If loading fails (e.g. the database isn't up yet), the next
// request retries and /api/health reports the problem.
export async function register() {
  if (process.env.NEXT_RUNTIME === "nodejs") {
    const { getEngine } = await import("./lib/engine");
    await getEngine().catch(() => undefined);
  }
}
