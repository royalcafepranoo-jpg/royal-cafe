"use client";

import { AlertTriangle, ArrowRight, CheckCircle2, Loader2, QrCode } from "lucide-react";
import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useEffect, useState } from "react";

import { useStore } from "@/context/StoreContext";
import { resolveQrToken } from "@/lib/api";
import { pickLogoImage } from "@/lib/dishImages";
import { resolveMediaUrl } from "@/lib/format";
import type { PublicQRResolution } from "@/types/api";

export default function QrLandingPage() {
  const params = useParams<{ token: string }>();
  const router = useRouter();
  const { setQrSession } = useStore();

  const [resolved, setResolved] = useState<PublicQRResolution | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!params?.token) return;
    let active = true;
    setLoading(true);
    setError(null);
    resolveQrToken(params.token)
      .then((res) => {
        if (!active) return;
        setResolved(res);
        setQrSession(res.qr_token, res.table_number, res.restaurant);
      })
      .catch((err) => {
        if (!active) return;
        setError(
          err instanceof Error
            ? err.message
            : "This table QR code could not be verified.",
        );
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [params?.token, setQrSession]);

  if (loading) {
    return (
      <div className="mx-auto flex max-w-md flex-col items-center justify-center px-4 py-20 text-center">
        <Loader2 className="h-8 w-8 animate-spin text-brand-accent" aria-hidden="true" />
        <p className="mt-4 font-display text-lg font-semibold text-brand-ink">
          Verifying your table QR code...
        </p>
      </div>
    );
  }

  if (error || !resolved) {
    return (
      <div className="mx-auto max-w-md space-y-5 px-4 py-16 text-center">
        <div className="mx-auto flex h-14 w-14 items-center justify-center rounded-full bg-red-50 text-red-700">
          <AlertTriangle className="h-6 w-6" aria-hidden="true" />
        </div>
        <h1 className="font-display text-2xl font-bold text-brand-ink">
          Table QR Unavailable
        </h1>
        <p className="text-sm text-brand-muted">
          {error ?? "This QR code is invalid or disabled. Ask staff for assistance or order takeaway/delivery."}
        </p>
        <div className="flex flex-col gap-2.5 sm:flex-row sm:justify-center">
          <Link
            href="/menu"
            className="inline-flex min-h-[46px] items-center justify-center rounded-full bg-brand-accent px-5 py-2.5 text-sm font-semibold text-white"
          >
            Browse Menu
          </Link>
          <Link
            href="/"
            className="inline-flex min-h-[46px] items-center justify-center rounded-lg border border-brand-border bg-white px-5 py-2.5 text-sm font-semibold text-brand-ink"
          >
            Go Home
          </Link>
        </div>
      </div>
    );
  }

  const logoSrc = resolveMediaUrl(pickLogoImage(resolved.restaurant.logo_url), "/images/royal-logo.jpg");

  return (
    <div className="mx-auto max-w-md px-4 py-12">
      <div className="space-y-6 rounded-3xl border border-brand-border bg-white p-6 text-center shadow-soft">
        <img
          src={logoSrc}
          alt={resolved.restaurant.name}
          className="mx-auto h-20 w-20 rounded-full border-2 border-brand-gold/50 object-cover shadow-soft"
        />

        <div className="space-y-2">
          <h1 className="font-display text-2xl font-bold text-brand-ink">
            {resolved.restaurant.name}
          </h1>
          <div className="inline-flex items-center gap-2 rounded-full border border-emerald-200 bg-emerald-50 px-4 py-1.5 text-sm font-semibold text-emerald-900">
            <QrCode className="h-4 w-4 text-emerald-700" aria-hidden="true" />
            <span>{resolved.table_number}</span>
            {resolved.table_label && (
              <span className="font-normal text-emerald-800">· {resolved.table_label}</span>
            )}
          </div>
        </div>

        <div className="flex items-center justify-center gap-2 text-xs text-brand-muted">
          <CheckCircle2 className="h-4 w-4 text-emerald-700" aria-hidden="true" />
          <span>Table verified. Your order will be served directly here.</span>
        </div>

        <button
          type="button"
          onClick={() => router.push("/menu")}
          className="inline-flex min-h-[48px] w-full items-center justify-center gap-2 rounded-full bg-brand-accent px-5 py-3 text-sm font-semibold text-white hover:bg-brand-accent-hover"
        >
          <span>Browse Menu &amp; Order</span>
          <ArrowRight className="h-4 w-4" aria-hidden="true" />
        </button>
      </div>
    </div>
  );
}
