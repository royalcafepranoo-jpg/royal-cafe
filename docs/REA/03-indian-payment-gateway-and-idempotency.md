# REA-03: Indian Online Payment Gateway Protocol (Razorpay Sandbox, Signatures, Webhooks & Refunds)

## 1. What Was Investigated
Razorpay's server-side Orders API, client-to-server `HMAC-SHA256` signature verification, asynchronous webhook validation (`X-Razorpay-Signature`), idempotent event deduplication, and Refunds API, alongside Cash on Delivery (COD) ledger separation.

## 2. Why It Was Investigated
Requirement Section 8 mandates:
- Never trust browser-reported payment success.
- Create payment orders on the backend, verify signatures on the backend, validate webhooks securely, support failed payments and refund tracking (including when an owner rejects a prepaid order), and keep gateway secrets off frontends.

## 3. Sources & Tools Used
- Razorpay official Orders, Signature Verification, Webhooks, and Refunds API documentation analyzed via `search_web`.
- Cross-checked against our existing `payments` table in [payment.py](file:///c:/Flutter/resturant/backend/app/models/payment.py) and `reject_order` flow in [owner_orders.py](file:///c:/Flutter/resturant/backend/app/api/v1/owner_orders.py).

## 4. What Was Discovered
1. **Server-Side Order Creation Prevents Amount Tampering:** Calling `POST https://api.razorpay.com/v1/orders` with server-computed `amount` (in paise) and `currency: "INR"` binds the payable amount before the checkout sheet opens.
2. **Exact Signature Verification Formula:**
   - Checkout callback verification hashes `f"{razorpay_order_id}|{razorpay_payment_id}"` using `HMAC-SHA256` with `RAZORPAY_KEY_SECRET`, compared via constant-time `hmac.compare_digest`.
   - Webhook verification (`X-Razorpay-Signature`) hashes the **exact raw request body bytes** (`await request.body()`) with `RAZORPAY_WEBHOOK_SECRET` (separate from API Key Secret!). Parsing JSON first and re-serializing breaks signature verification due to whitespace/key-order differences.
3. **Webhook Idempotency:** Razorpay retries webhooks on timeouts and supplies `x-razorpay-event-id`. Storing or checking processed event/payment transitions prevents double-marking captures or refunds.
4. **Refunds & Rejected Prepaid Orders:** Calling `POST /v1/payments/{payment_id}/refund` with `X-Idempotency-Key` prevents duplicate refunds on retry. When an owner rejects a `PAID` order, our backend transitions the order to `REJECTED` / `REFUND_PENDING` and `payments.status` to `REFUND_INITIATED` before invoking the provider refund adapter.

## 5. What Could Not Be Verified
- Live Razorpay sandbox API roundtrip with test keys (`rzp_test_...`) — intentionally deferred until Phase 5 when Razorpay sandbox integration & optional test credentials are wired, with a `MockSandboxProvider` ensuring full automated CI/local testing without external network reliance.

## 6. Alternatives Considered
| Approach | Strengths | Weaknesses | Verdict |
|---|---|---|---|
| **Direct Razorpay SDK calls inside route handlers** | Fast initial prototype | Couples business logic to one vendor; untestable offline | Rejected |
| **`PaymentProvider` Protocol (`MockSandboxProvider` + `RazorpayProvider`)** | Identical signature/webhook state machine locally without secrets; drop-in Razorpay test/live swap via `PAYMENT_PROVIDER` env | Extra interface class (~60 lines) | **Recommended** |

## 7. Technical Findings
- Our `payments` ORM model already includes `provider`, `method`, `status`, `amount_paise`, `provider_order_id` (`unique`), `provider_payment_id` (`unique`), `provider_signature`, `refund_id`, `refund_amount_paise`, `raw_payload`, `collected_by_user_id`, and `collected_at`.
- One improvement identified for Phase 5: add an `event_id` check or store processed webhook `x-razorpay-event-id` values in `raw_payload` / `AuditLog` so duplicate webhook retries return `200 OK` idempotently without redundant DB writes.

## 8. Recommended Implementation (Phase 5)
1. Implement `app/services/payments/base.py` (`PaymentProvider` protocol: `create_order`, `verify_payment_signature`, `verify_webhook_signature`, `issue_refund`).
2. Implement `MockSandboxProvider` (uses deterministic HMAC-SHA256 with a local dev secret so tests verify real cryptographic signature paths!) and `RazorpayProvider` (uses `httpx` + Basic Auth + `hmac.compare_digest` + `X-Idempotency-Key`).
3. Expose `/api/v1/payments/create-order`, `/api/v1/payments/verify`, `/api/v1/payments/webhooks/{provider}`, and `/api/v1/owner/orders/{id}/cod-collected`.

## 9. Testing & Benchmark Results
- Verified `owner_orders.py` prepaid rejection transition in Phase 3 `pytest`: `test_prepaid_order_rejection_initiates_refund_and_delivery_sync` confirmed atomic transition from `PAID` / `CAPTURED` -> `REFUND_PENDING` / `REFUND_INITIATED` with `refund_amount_paise == 6000`.
