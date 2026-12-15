# Product

<!-- impeccable:product-schema 1 -->

## Platform

web (customer ordering site) + android (owner operations app, Phase 4)

## Stack

Next.js (App Router) + React + TypeScript + Tailwind CSS (customer website); Python FastAPI + PostgreSQL/PostGIS (backend API); Flutter (owner Android app)

## Users

- **Restaurant Guests (India):** Dine-in guests scanning table QR codes, home delivery customers within polygon zones, and takeaway customers ordering on mobile web without creating an account.
- **Restaurant Owner & Staff:** Manage restaurant settings, menu, tables/QR codes, delivery boundaries, incoming order acceptance/preparation, payments, and sales reports.

## Product Purpose

A commercial, single-restaurant online ordering and kitchen operations platform with zero app-install friction for guests, strict server-side pricing/tax/geospatial integrity, and reliable real-time order delivery to the owner.

## Constraints & Brand Commitments

- **Neutral Configurable Branding (Assumed until client assets arrive):** Temporary neutral restaurant name, logo placeholder, theme colors, opening hours, and contact info stored in backend configuration and dynamically applied on the frontend.
- **Tax & Payment Integrity:** Tax rate and label are configurable (no hardcoded GST rates); prices and totals are computed strictly on the backend.
- **Mobile-First Design:** 44px+ touch targets, clear typography, high contrast, appetizing food photography, no cluttered gradients or unnecessary animations.
