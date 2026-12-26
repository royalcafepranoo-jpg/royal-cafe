"use client";

import { Search } from "lucide-react";
import { useEffect, useMemo, useState } from "react";

import { DishCard } from "@/components/DishCard";
import { ItemDetailSheet } from "@/components/ItemDetailSheet";
import { fetchPublicMenu, fetchSnapshot, loadWithSnapshot } from "@/lib/api";
import type { Category, MenuItem } from "@/types/api";

type DietaryFilter = "ALL" | "VEG" | "NON_VEG";

export default function MenuPage() {
  const [categories, setCategories] = useState<Category[]>([]);
  const [items, setItems] = useState<MenuItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [selectedCategory, setSelectedCategory] = useState<string>("ALL");
  const [dietary, setDietary] = useState<DietaryFilter>("ALL");
  const [searchQuery, setSearchQuery] = useState("");
  const [selectedItem, setSelectedItem] = useState<MenuItem | null>(null);

  useEffect(() => {
    let active = true;
    setLoading(true);
    setError(null);
    const saved = fetchSnapshot().then((snapshot) => snapshot?.menu ?? null);
    loadWithSnapshot(fetchPublicMenu(), saved, (res) => {
      if (!active) return;
      setCategories(res.categories);
      setItems(res.items);
      setLoading(false);
    })
      .catch((err) => {
        if (!active) return;
        setError(err instanceof Error ? err.message : "Failed to load menu.");
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, []);

  const filteredItems = useMemo(() => {
    const query = searchQuery.trim().toLowerCase();
    return items.filter((item) => {
      if (selectedCategory !== "ALL" && item.category_id !== selectedCategory) return false;
      if (dietary !== "ALL" && item.dietary_type !== dietary) return false;
      if (query) {
        const hay = `${item.name} ${item.description ?? ""}`.toLowerCase();
        if (!hay.includes(query)) return false;
      }
      return true;
    });
  }, [items, selectedCategory, dietary, searchQuery]);

  const groupedByCategory = useMemo(() => {
    return categories
      .map((cat) => ({
        category: cat,
        dishes: filteredItems.filter((item) => item.category_id === cat.id),
      }))
      .filter((group) => group.dishes.length > 0);
  }, [categories, filteredItems]);

  return (
    <div className="mx-auto max-w-6xl space-y-6 px-4 py-6 sm:px-6">
      <div>
        <p className="text-xs font-semibold uppercase tracking-[0.25em] text-brand-accent">
          Made fresh to order
        </p>
        <h1 className="mt-1 font-display text-3xl font-bold tracking-tight text-brand-ink sm:text-4xl">
          Our Menu
        </h1>
        <p className="mt-2 text-sm text-brand-muted">
          Tap a dish to pick a size, add notes for the kitchen, or add it to your order.
        </p>
      </div>

      {/* Search & Filter Bar */}
      <div className="sticky top-[68px] z-30 -mx-4 space-y-3 border-b border-brand-border bg-brand-surface/90 px-4 py-3 backdrop-blur-md sm:mx-0 sm:rounded-2xl sm:border sm:bg-white/90 sm:px-4 sm:shadow-soft">
        <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <div className="relative flex-1">
            <Search
              className="pointer-events-none absolute left-4 top-1/2 h-4 w-4 -translate-y-1/2 text-brand-muted"
              aria-hidden="true"
            />
            <input
              type="search"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder="Search pizza, pasta, shakes..."
              aria-label="Search menu dishes"
              className="min-h-[46px] w-full rounded-full border border-brand-border bg-white pl-10 pr-4 text-sm text-brand-ink placeholder:text-brand-muted/70 focus:border-brand-gold focus:outline-none focus:ring-2 focus:ring-brand-gold/30"
            />
          </div>

          <div className="flex items-center gap-2" role="group" aria-label="Dietary filter">
            {(
              [
                { value: "ALL", label: "All" },
                { value: "VEG", label: "Veg" },
                { value: "NON_VEG", label: "Non-Veg" },
              ] as const
            ).map((option) => (
              <button
                key={option.value}
                type="button"
                onClick={() => setDietary(option.value)}
                className={`min-h-[44px] rounded-full border px-4 text-xs font-semibold transition-colors ${
                  dietary === option.value
                    ? "border-brand-primary bg-brand-primary text-white"
                    : "border-brand-border bg-white text-brand-ink hover:border-brand-gold"
                }`}
              >
                {option.label}
              </button>
            ))}
          </div>
        </div>

        {/* Category Pills */}
        {categories.length > 0 && (
          <div className="no-scrollbar flex gap-2 overflow-x-auto pb-0.5">
            <button
              type="button"
              onClick={() => setSelectedCategory("ALL")}
              className={`min-h-[44px] shrink-0 rounded-full px-4 text-xs font-semibold transition-colors ${
                selectedCategory === "ALL"
                  ? "bg-brand-primary text-brand-gold"
                  : "border border-brand-border bg-white text-brand-ink hover:border-brand-gold"
              }`}
            >
              All Categories
            </button>
            {categories.map((cat) => (
              <button
                key={cat.id}
                type="button"
                onClick={() => setSelectedCategory(cat.id)}
                className={`min-h-[44px] shrink-0 rounded-full px-4 text-xs font-semibold transition-colors ${
                  selectedCategory === cat.id
                    ? "bg-brand-primary text-brand-gold"
                    : "border border-brand-border bg-white text-brand-ink hover:border-brand-gold"
                }`}
              >
                {cat.name}
              </button>
            ))}
          </div>
        )}
      </div>

      {loading ? (
        <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
          {[0, 1, 2, 3, 4, 5].map((n) => (
            <div key={n} className="h-80 animate-pulse rounded-2xl bg-stone-200/70" />
          ))}
        </div>
      ) : error ? (
        <div className="rounded-xl border border-red-200 bg-red-50 p-6 text-center text-sm text-red-900">
          {error}
        </div>
      ) : groupedByCategory.length === 0 ? (
        <div className="rounded-2xl border border-brand-border bg-white p-10 text-center shadow-soft">
          <p className="font-display text-base font-semibold text-brand-ink">
            No matching dishes found
          </p>
          <p className="mt-1 text-sm text-brand-muted">
            Try clearing your search text or changing the dietary filter.
          </p>
        </div>
      ) : (
        <div className="space-y-12">
          {groupedByCategory.map(({ category, dishes }) => (
            <section key={category.id} aria-labelledby={`cat-${category.id}`} className="scroll-mt-40 space-y-5">
              <div className="space-y-2">
                <div className="flex items-baseline gap-3">
                  <h2
                    id={`cat-${category.id}`}
                    className="font-display text-2xl font-bold tracking-tight text-brand-ink"
                  >
                    {category.name}
                  </h2>
                  <span className="text-sm text-brand-muted">{dishes.length}</span>
                </div>
                <div className="gold-rule" />
                {category.description && (
                  <p className="text-sm text-brand-muted">{category.description}</p>
                )}
              </div>
              <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
                {dishes.map((item) => (
                  <DishCard key={item.id} item={item} onSelect={setSelectedItem} />
                ))}
              </div>
            </section>
          ))}
        </div>
      )}

      <ItemDetailSheet item={selectedItem} onClose={() => setSelectedItem(null)} />
    </div>
  );
}
