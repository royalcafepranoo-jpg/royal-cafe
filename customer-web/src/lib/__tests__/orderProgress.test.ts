import { describe, expect, it } from "vitest";

import { getLifecycleSteps, getOrderStage, getPrepCountdown } from "@/lib/orderProgress";

const base = {
  status: "PREPARING",
  estimated_prep_minutes: 20,
  accepted_at: "2026-12-15T11:45:00Z",
  status_history: [],
};

describe("getOrderStage", () => {
  it("maps each status to an illustration", () => {
    expect(getOrderStage("PENDING")).toBe("waiting");
    expect(getOrderStage("ACCEPTED")).toBe("cooking");
    expect(getOrderStage("OUT_FOR_DELIVERY")).toBe("on_the_way");
    expect(getOrderStage("SERVED")).toBe("done");
    expect(getOrderStage("REJECTED")).toBe("failed");
  });
});

describe("getLifecycleSteps", () => {
  it("ends delivery orders with Delivered", () => {
    expect(getLifecycleSteps("DELIVERY").at(-1)).toBe("DELIVERED");
    expect(getLifecycleSteps("TAKEAWAY").at(-1)).toBe("COLLECTED");
  });
});

describe("getPrepCountdown", () => {
  it("counts down from when the order was accepted", () => {
    const c = getPrepCountdown(base, new Date("2026-12-15T11:55:00Z"));
    expect(c).toEqual({ minutesLeft: 10, progress: 0.5, overdue: false });
  });

  it("falls back to status history when accepted_at is missing", () => {
    const c = getPrepCountdown(
      {
        ...base,
        accepted_at: null,
        status_history: [
          {
            id: "h1",
            from_status: "PENDING",
            to_status: "ACCEPTED",
            note: null,
            created_at: "2026-12-15T11:50:00Z",
          },
        ],
      },
      new Date("2026-12-15T11:55:30Z"),
    );
    expect(c?.minutesLeft).toBe(15);
  });

  it("reports overdue instead of negative minutes", () => {
    const c = getPrepCountdown(base, new Date("2026-12-15T12:30:00Z"));
    expect(c).toEqual({ minutesLeft: 0, progress: 1, overdue: true });
  });

  it("is null before the kitchen accepts or without an estimate", () => {
    expect(getPrepCountdown({ ...base, status: "PENDING" }, new Date())).toBeNull();
    expect(getPrepCountdown({ ...base, estimated_prep_minutes: null }, new Date())).toBeNull();
  });
});
