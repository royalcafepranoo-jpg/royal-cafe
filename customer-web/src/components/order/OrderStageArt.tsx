import type { OrderStage } from "@/lib/orderProgress";

/**
 * Small animated illustration for each order stage, drawn as inline SVG and
 * animated with the order-* CSS classes in globals.css. Decorative only.
 */
export function OrderStageArt({ stage }: { stage: OrderStage }) {
  return (
    <div className="mx-auto h-36 w-36" aria-hidden="true">
      {stage === "waiting" && <WaitingArt />}
      {stage === "cooking" && <CookingArt />}
      {stage === "ready" && <ReadyArt />}
      {stage === "on_the_way" && <ScooterArt />}
      {stage === "done" && <DoneArt />}
      {stage === "failed" && <FailedArt />}
    </div>
  );
}

const NAVY = "rgb(var(--brand-primary))";
const GOLD = "rgb(var(--brand-gold))";
const ACCENT = "rgb(var(--brand-accent))";
const SOFT = "rgb(var(--brand-gold) / 0.18)";

/** Bell with ripples: the restaurant is being asked to confirm. */
function WaitingArt() {
  return (
    <svg viewBox="0 0 120 120" className="h-full w-full">
      <circle cx="60" cy="62" r="34" fill="none" stroke={GOLD} strokeWidth="2" className="order-ring" />
      <circle cx="60" cy="62" r="34" fill="none" stroke={GOLD} strokeWidth="2" className="order-ring order-ring-2" />
      <circle cx="60" cy="62" r="36" fill={SOFT} />
      <g className="order-wobble">
        <path d="M60 34 a4 4 0 0 1 4 4 v2 c10 3 16 12 16 23 v10 l6 7 H34 l6-7 V63 c0-11 6-20 16-23 v-2 a4 4 0 0 1 4-4z" fill={NAVY} />
        <circle cx="60" cy="86" r="5" fill={GOLD} />
      </g>
    </svg>
  );
}

/** Pot on a flame with rising steam and a rattling lid. */
function CookingArt() {
  return (
    <svg viewBox="0 0 120 120" className="h-full w-full">
      <circle cx="60" cy="64" r="44" fill={SOFT} />
      <path d="M46 40 q-4 -8 0 -14 q4 -6 0 -12" fill="none" stroke={GOLD} strokeWidth="3" strokeLinecap="round" className="order-steam" />
      <path d="M60 38 q-4 -8 0 -14 q4 -6 0 -12" fill="none" stroke={GOLD} strokeWidth="3" strokeLinecap="round" className="order-steam order-steam-2" />
      <path d="M74 40 q-4 -8 0 -14 q4 -6 0 -12" fill="none" stroke={GOLD} strokeWidth="3" strokeLinecap="round" className="order-steam order-steam-3" />
      <g className="order-lid">
        <rect x="32" y="44" width="56" height="6" rx="3" fill={NAVY} />
        <rect x="55" y="38" width="10" height="6" rx="3" fill={GOLD} />
      </g>
      <path d="M30 52 h60 v22 a12 12 0 0 1 -12 12 H42 a12 12 0 0 1 -12 -12z" fill={NAVY} />
      <rect x="22" y="56" width="10" height="5" rx="2.5" fill={NAVY} />
      <rect x="88" y="56" width="10" height="5" rx="2.5" fill={NAVY} />
      <path d="M38 64 h44" stroke={GOLD} strokeWidth="2" strokeLinecap="round" opacity="0.6" />
      <path d="M50 102 q-6 -8 0 -14 q2 6 6 4 q-2 -6 4 -10 q4 8 0 12 q4 0 4 -4 q6 6 0 12z" fill={ACCENT} className="order-flame" />
      <path d="M66 102 q-4 -6 0 -10 q2 4 4 3 q2 4 -1 7z" fill={GOLD} className="order-flame order-flame-2" />
      <rect x="36" y="102" width="48" height="4" rx="2" fill={NAVY} opacity="0.25" />
    </svg>
  );
}

/** Serving cloche with sparkles: food is ready. */
function ReadyArt() {
  return (
    <svg viewBox="0 0 120 120" className="h-full w-full">
      <circle cx="60" cy="64" r="44" fill={SOFT} />
      <g className="order-pop">
        <path d="M26 82 a34 34 0 0 1 68 0z" fill={NAVY} />
        <circle cx="60" cy="44" r="5" fill={GOLD} />
        <rect x="18" y="82" width="84" height="7" rx="3.5" fill={GOLD} />
        <path d="M40 70 a22 22 0 0 1 12 -16" fill="none" stroke="white" strokeWidth="3" strokeLinecap="round" opacity="0.5" />
      </g>
      <path d="M22 34 l3 7 7 3 -7 3 -3 7 -3 -7 -7 -3 7 -3z" fill={GOLD} className="order-twinkle" />
      <path d="M96 26 l2 5 5 2 -5 2 -2 5 -2 -5 -5 -2 5 -2z" fill={ACCENT} className="order-twinkle order-twinkle-2" />
      <path d="M100 60 l2 4 4 2 -4 2 -2 4 -2 -4 -4 -2 4 -2z" fill={GOLD} className="order-twinkle order-twinkle-3" />
    </svg>
  );
}

/** Scooter riding along a moving road. */
function ScooterArt() {
  return (
    <svg viewBox="0 0 120 120" className="h-full w-full">
      <circle cx="60" cy="60" r="44" fill={SOFT} />
      <line x1="8" y1="96" x2="112" y2="96" stroke={NAVY} strokeWidth="3" strokeLinecap="round" opacity="0.35" className="order-road" />
      <g className="order-bob">
        <rect x="30" y="42" width="24" height="20" rx="4" fill={GOLD} />
        <path d="M30 70 h40 l8 -22 h8" fill="none" stroke={NAVY} strokeWidth="5" strokeLinecap="round" strokeLinejoin="round" />
        <path d="M34 70 a10 10 0 0 1 20 0z" fill={NAVY} />
        <circle cx="62" cy="40" r="7" fill={NAVY} />
        <path d="M58 48 l-6 18 h10 l4 -10 6 4" fill="none" stroke={NAVY} strokeWidth="5" strokeLinecap="round" strokeLinejoin="round" />
        <circle cx="40" cy="84" r="9" fill="white" stroke={NAVY} strokeWidth="5" />
        <circle cx="82" cy="84" r="9" fill="white" stroke={NAVY} strokeWidth="5" />
      </g>
    </svg>
  );
}

/** Check mark that draws itself. */
function DoneArt() {
  return (
    <svg viewBox="0 0 120 120" className="h-full w-full">
      <circle cx="60" cy="60" r="44" fill="rgb(16 185 129 / 0.15)" className="order-pop" />
      <circle cx="60" cy="60" r="30" fill="rgb(4 120 87)" className="order-pop" />
      <path d="M46 61 l10 10 l19 -21" fill="none" stroke="white" strokeWidth="6" strokeLinecap="round" strokeLinejoin="round" className="order-draw" />
    </svg>
  );
}

function FailedArt() {
  return (
    <svg viewBox="0 0 120 120" className="h-full w-full">
      <circle cx="60" cy="60" r="44" fill="rgb(185 28 28 / 0.1)" />
      <circle cx="60" cy="60" r="30" fill="rgb(185 28 28)" />
      <path d="M49 49 l22 22 M71 49 l-22 22" stroke="white" strokeWidth="6" strokeLinecap="round" />
    </svg>
  );
}
