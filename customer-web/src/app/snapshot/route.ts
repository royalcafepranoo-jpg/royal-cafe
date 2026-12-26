import type { PublicMenuResponse, RestaurantConfig, StorefrontSnapshot } from "@/types/api";

/**
 * Last known restaurant details and menu, kept by the website host and served
 * instantly while the API server wakes up. Pages always follow it with live data.
 */
export const dynamic = "force-static";
export const revalidate = 60;
export const maxDuration = 60;

const API_BASE_URL =
  process.env.NEXT_PUBLIC_API_BASE_URL?.replace(/\/$/, "") ?? "http://localhost:8000/api/v1";

async function getJson<T>(path: string): Promise<T> {
  const response = await fetch(`${API_BASE_URL}${path}`, {
    cache: "no-store",
    signal: AbortSignal.timeout(50_000),
  });
  if (!response.ok) throw new Error(`Snapshot source ${path} returned ${response.status}`);
  return (await response.json()) as T;
}

export async function GET() {
  let snapshot: StorefrontSnapshot | null = null;
  try {
    const [restaurant, menu] = await Promise.all([
      getJson<RestaurantConfig>("/public/restaurant"),
      getJson<PublicMenuResponse>("/public/menu"),
    ]);
    snapshot = { restaurant, menu };
  } catch (err) {
    // A failed refresh must throw, so the host keeps serving the last good copy.
    // A build has no earlier copy to keep and must not fail over a sleeping API.
    if (process.env.NEXT_PHASE !== "phase-production-build") throw err;
  }
  return Response.json(snapshot);
}
