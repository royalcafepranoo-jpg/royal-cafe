"use client";

import { useEffect, useState } from "react";

const CONFETTI_COLORS = [
  "rgb(var(--brand-gold))",
  "rgb(var(--brand-accent))",
  "rgb(var(--brand-primary))",
  "rgb(16 185 129)",
];

/**
 * Full-screen "Order placed!" moment shown once, right after checkout:
 * a check that draws itself and a short burst of confetti. It fades out on
 * its own after about 3 seconds and can be tapped away sooner.
 */
export function OrderCelebration({ orderNumber, onDone }: { orderNumber: string; onDone: () => void }) {
  const [visible, setVisible] = useState(true);

  useEffect(() => {
    const timer = setTimeout(() => {
      setVisible(false);
      onDone();
    }, 3000);
    return () => clearTimeout(timer);
  }, [onDone]);

  if (!visible) return null;

  // Fixed layout so server and client render the same pieces.
  const pieces = Array.from({ length: 28 }, (_, i) => ({
    left: `${(i * 37) % 100}%`,
    delay: `${(i % 7) * 0.08}s`,
    drift: `${((i * 53) % 120) - 60}px`,
    color: CONFETTI_COLORS[i % CONFETTI_COLORS.length],
    size: 6 + (i % 3) * 2,
    round: i % 2 === 0,
  }));

  return (
    <div
      role="status"
      aria-live="polite"
      className="order-celebration fixed inset-0 z-50 flex items-center justify-center bg-brand-surface/90 backdrop-blur-sm"
      onClick={() => {
        setVisible(false);
        onDone();
      }}
    >
      <div className="pointer-events-none absolute inset-x-0 top-0 h-0" aria-hidden="true">
        {pieces.map((p, i) => (
          <span
            key={i}
            className="order-confetti absolute top-0"
            style={
              {
                left: p.left,
                width: p.size,
                height: p.round ? p.size : p.size * 1.6,
                background: p.color,
                borderRadius: p.round ? "9999px" : "2px",
                animationDelay: p.delay,
                "--drift": p.drift,
              } as React.CSSProperties
            }
          />
        ))}
      </div>

      <div className="order-pop mx-4 w-full max-w-sm rounded-3xl border border-brand-border bg-white p-8 text-center shadow-lift">
        <svg viewBox="0 0 120 120" className="mx-auto h-28 w-28" aria-hidden="true">
          <circle cx="60" cy="60" r="46" fill="rgb(var(--brand-gold) / 0.2)" />
          <circle cx="60" cy="60" r="32" fill="rgb(var(--brand-primary))" />
          <path
            d="M45 61 l10 10 l20 -22"
            fill="none"
            stroke="rgb(var(--brand-gold))"
            strokeWidth="7"
            strokeLinecap="round"
            strokeLinejoin="round"
            className="order-draw"
          />
        </svg>
        <p className="mt-4 font-display text-2xl font-bold text-brand-ink">Order placed!</p>
        <p className="mt-1 text-sm text-brand-muted">
          {orderNumber} has been sent to the kitchen.
        </p>
      </div>
    </div>
  );
}
