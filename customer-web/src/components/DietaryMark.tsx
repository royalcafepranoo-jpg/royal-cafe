import type { DietaryType } from "@/types/api";

export function DietaryMark({ type }: { type: DietaryType }) {
  if (type === "NONE") return null;

  const isVeg = type === "VEG";
  const isEgg = type === "EGG";
  const color = isVeg ? "#15803D" : isEgg ? "#B45309" : "#B91C1C";
  const label = isVeg ? "Vegetarian" : isEgg ? "Contains egg" : "Non-vegetarian";

  return (
    <span
      className="inline-flex h-4 w-4 shrink-0 items-center justify-center rounded-[3px] border bg-white"
      style={{ borderColor: color }}
      title={label}
      aria-label={label}
    >
      <span
        className="h-2 w-2 rounded-full"
        style={{ backgroundColor: color }}
      />
    </span>
  );
}
