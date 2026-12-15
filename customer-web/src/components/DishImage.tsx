"use client";

import { useEffect, useRef, useState } from "react";

import { LOGO_IMAGE, pickDishImage } from "@/lib/dishImages";
import { resolveMediaUrl } from "@/lib/format";

interface DishImageProps {
  name: string;
  imageUrl: string | null | undefined;
  className?: string;
  /** Eager-load images that are above the fold (hero, detail sheet). */
  priority?: boolean;
}

/**
 * Dish photo. When a dish has no photo, or the photo fails to load
 * (offline, blocked host, removed file), shows the Royal logo on a cream tile.
 */
export function DishImage({ name, imageUrl, className = "", priority = false }: DishImageProps) {
  const picked = pickDishImage(name, imageUrl);
  const primary = picked ? resolveMediaUrl(picked, LOGO_IMAGE) : null;
  const [failed, setFailed] = useState(false);
  const [loaded, setLoaded] = useState(false);
  const imgRef = useRef<HTMLImageElement>(null);

  useEffect(() => {
    setFailed(false);
    setLoaded(false);
  }, [primary]);

  // Cached images can finish loading before React attaches onLoad.
  useEffect(() => {
    const img = imgRef.current;
    if (img?.complete && img.naturalWidth > 0) setLoaded(true);
  }, [primary, failed]);

  if (!primary || failed) {
    return (
      <div
        className={`flex h-full w-full items-center justify-center bg-gradient-to-br from-[#FBF6EA] to-[#F1E6CC] ${className}`}
        role="img"
        aria-label={name}
      >
        <img
          src={LOGO_IMAGE}
          alt=""
          aria-hidden="true"
          className="h-3/4 max-h-40 w-auto rounded-full object-contain opacity-90 mix-blend-multiply"
        />
      </div>
    );
  }

  return (
    <img
      ref={imgRef}
      src={primary}
      alt={name}
      loading={priority ? "eager" : "lazy"}
      decoding="async"
      referrerPolicy="no-referrer"
      onLoad={() => setLoaded(true)}
      onError={() => setFailed(true)}
      className={`h-full w-full object-cover transition-[opacity,transform] duration-500 ${
        loaded ? "opacity-100" : "opacity-0"
      } ${className}`}
    />
  );
}
