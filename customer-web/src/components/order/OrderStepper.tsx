import { Check } from "lucide-react";

/**
 * Horizontal progress tracker. Finished steps are filled, the connecting
 * line grows as the order moves on, and the current step pulses.
 */
export function OrderStepper({
  steps,
  currentIndex,
  labels,
}: {
  steps: string[];
  currentIndex: number;
  labels: Record<string, string>;
}) {
  const last = steps.length - 1;
  const fill = last > 0 ? Math.max(0, Math.min(1, currentIndex / last)) : 0;

  return (
    <div className="relative pt-1">
      <div
        className="absolute top-[17px] h-1 rounded-full bg-brand-border"
        style={{ left: `${50 / steps.length}%`, right: `${50 / steps.length}%` }}
        aria-hidden="true"
      >
        <div
          className="h-full rounded-full bg-brand-accent transition-[width] duration-700 ease-out"
          style={{ width: `${fill * 100}%` }}
        />
      </div>
      <ol className="relative grid gap-x-1" style={{ gridTemplateColumns: `repeat(${steps.length}, minmax(0, 1fr))` }}>
        {steps.map((step, index) => {
          const done = index < currentIndex;
          const current = index === currentIndex;
          return (
            <li key={step} className="flex flex-col items-center gap-2 text-center" aria-current={current ? "step" : undefined}>
              <span
                className={`flex h-8 w-8 items-center justify-center rounded-full text-xs font-bold transition-colors duration-500 ${
                  done
                    ? "bg-brand-accent text-white"
                    : current
                      ? "order-step-current bg-brand-primary text-brand-gold"
                      : "border-2 border-brand-border bg-white text-brand-muted"
                }`}
              >
                {done ? <Check className="h-4 w-4" aria-hidden="true" /> : index + 1}
              </span>
              <span
                className={`px-0.5 text-[11px] leading-tight sm:text-xs ${
                  current ? "font-bold text-brand-ink" : done ? "font-medium text-brand-ink" : "text-brand-muted"
                }`}
              >
                {labels[step] ?? step}
              </span>
            </li>
          );
        })}
      </ol>
    </div>
  );
}
