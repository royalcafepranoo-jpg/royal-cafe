import type { OrderType, PublicOrder } from "@/types/api";

/** Which illustration the tracking page shows for the order's current state. */
export type OrderStage = "waiting" | "cooking" | "ready" | "on_the_way" | "done" | "failed";

export function getOrderStage(status: string): OrderStage {
  switch (status) {
    case "PENDING":
      return "waiting";
    case "ACCEPTED":
    case "PREPARING":
      return "cooking";
    case "READY":
      return "ready";
    case "OUT_FOR_DELIVERY":
      return "on_the_way";
    case "DELIVERED":
    case "COLLECTED":
    case "SERVED":
      return "done";
    default:
      return "failed";
  }
}

export function getLifecycleSteps(orderType: OrderType): string[] {
  if (orderType === "DELIVERY") {
    return ["PENDING", "ACCEPTED", "PREPARING", "READY", "OUT_FOR_DELIVERY", "DELIVERED"];
  }
  if (orderType === "TAKEAWAY") {
    return ["PENDING", "ACCEPTED", "PREPARING", "READY", "COLLECTED"];
  }
  return ["PENDING", "ACCEPTED", "PREPARING", "READY", "SERVED"];
}

/** When the kitchen accepted the order, or null if it hasn't yet. */
export function acceptedAt(order: Pick<PublicOrder, "accepted_at" | "status_history">): Date | null {
  if (order.accepted_at) return new Date(order.accepted_at);
  const step = order.status_history.find((s) => s.to_status === "ACCEPTED");
  return step ? new Date(step.created_at) : null;
}

export interface PrepCountdown {
  /** Whole minutes left, rounded up; 0 once the estimate has passed. */
  minutesLeft: number;
  /** Share of the prep time used so far, 0 to 1. */
  progress: number;
  /** True once the estimate has passed; we show "almost ready" then. */
  overdue: boolean;
}

/** Countdown for an order being cooked, or null when there is no estimate. */
export function getPrepCountdown(
  order: Pick<PublicOrder, "status" | "estimated_prep_minutes" | "accepted_at" | "status_history">,
  now: Date,
): PrepCountdown | null {
  if (getOrderStage(order.status) !== "cooking") return null;
  const prep = order.estimated_prep_minutes;
  const start = acceptedAt(order);
  if (!prep || !start) return null;
  const totalMs = prep * 60_000;
  const elapsedMs = Math.max(0, now.getTime() - start.getTime());
  const leftMs = totalMs - elapsedMs;
  return {
    minutesLeft: leftMs > 0 ? Math.ceil(leftMs / 60_000) : 0,
    progress: Math.min(1, elapsedMs / totalMs),
    overdue: leftMs <= 0,
  };
}
