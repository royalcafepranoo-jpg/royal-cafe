import { afterEach, describe, expect, it, vi } from "vitest";

import { ApiError, requestJson } from "@/lib/api";

describe("requestJson cold-start retry", () => {
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it("retries GET requests on 502/503 and network errors before succeeding", async () => {
    const fetchMock = vi
      .fn()
      .mockRejectedValueOnce(new TypeError("Failed to fetch"))
      .mockResolvedValueOnce(new Response("Bad Gateway", { status: 502 }))
      .mockResolvedValueOnce(
        new Response(JSON.stringify({ ok: true }), {
          status: 200,
          headers: { "Content-Type": "application/json" },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    const data = await requestJson<{ ok: boolean }>("/public/restaurant", undefined, [0, 0, 0]);
    expect(data).toEqual({ ok: true });
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });

  it("does not retry non-idempotent POST order submissions on 502", async () => {
    const fetchMock = vi.fn().mockResolvedValue(new Response("Bad Gateway", { status: 502 }));
    vi.stubGlobal("fetch", fetchMock);

    await expect(
      requestJson("/public/orders", { method: "POST", body: "{}" }, [0, 0]),
    ).rejects.toMatchObject({
      code: "SERVER_UNAVAILABLE",
      status: 502,
    } satisfies Partial<ApiError>);
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });
});
