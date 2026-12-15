# Reverse Engineering Anything (REA) — Investigation Ledger

This directory records technical investigations, protocol analyses, architectural comparisons, and empirical benchmarks conducted across the project lifecycle.

## Index of Investigations

| ID | Investigation | Scope / Phase | Key Outcome |
|---|---|---|---|
| [01](01-android-fcm-reliable-order-alerts.md) | Reliable Android Owner Order Alerts (FCM + Channels + Doze/OEM + Pull Sync) | Phase 4 | Hybrid 4-layer alert design: WebSocket + FCM `HIGH` priority channel + custom `res/raw` sound + foreground/reconnect `/owner/orders?status=PENDING` reconciliation |
| [02](02-flutter-owner-app-architecture-and-maps.md) | Flutter Owner App Architecture, Token Refresh & Map Polygon Editor | Phase 4 | Riverpod + `Dio` `QueuedInterceptor` (`Completer` single-flight refresh) + `flutter_map` OpenStreetMap vertex editor; identified `owner-app` manifest/Gradle gaps |
| [03](03-indian-payment-gateway-and-idempotency.md) | Indian Payment Gateway Protocol (Razorpay Orders, Signatures, Webhooks & Refunds) | Phase 5 | `PaymentProvider` abstraction (`mock` + `razorpay`), `hmac.compare_digest` verification, raw-body webhook validation + `x-razorpay-event-id` dedupe |
| [04](04-postgis-geospatial-and-backend-benchmarks.md) | Geospatial Polygon Validation, Argon2id & QR Generation Benchmarks | Phases 1–3 | Empirically measured 1,000 polygon checks in `2.56 ms`, Argon2id verify in `54.92 ms`, printable QR PNG in `24.04 ms` |
