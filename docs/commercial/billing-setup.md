# Commercial subscription checkout

## Current status

Updated 12 December 2026. Both Commercial functions are ACTIVE at version 3. The Commercial website and portal checkout-navigation changes are published; payment collection remains disabled. The release passed 135 automated tests, and the public £94/month calculator-to-sign-in handoff was verified in the browser. See the [12 December release record](release-2026-12-12.md) for commit IDs and verification limits.

The integration is implemented and tested with mocked Stripe/database adapters and real transactional database regression tests. It is **disabled by default**. No live charges, customer subscriptions, webhook endpoints or Stripe secrets were created by this release. Anonymous billing returned 401, cross-origin preflight returned 403, and the unsigned webhook returned 503 `webhook_unconfigured`. A disabled deployment is safe to use for membership status; it returns a clear checkout-not-enabled state after authentication.

**Authoritative Stripe account decision, 12 December 2026:** Adam explicitly approved using the existing Property Care 360 Stripe account for Commercial too. The selected live account is **`acct_1UMnEtDiULGT2IoB`**, the existing account associated with `propertycare360.co.uk`. This supersedes the earlier choice of the other connected account. Use this exact account ID for all future Commercial live setup, even when connector display names are similar.

Commercial still uses its separate Supabase project `banoyvyvkbnpbkwktoyo`, portal and billing handlers. Its own product, customer billing portal configuration, registered webhook and credentials must now be created or verified in `acct_1UMnEtDiULGT2IoB`. Their setup is pending; the account decision does not establish that the runtime has been configured. Do not change Domestic services, subscriptions, products or webhooks when configuring Commercial.

### Historical account objects — do not reuse

The former account `acct_1UPHodRZOLvyIAJG`, its product `pc360_commercial_membership`, and portal configuration `bpc_1UlccNRZOLvyIAJGEx3xjsX0` are historical references only. **Do not use those objects or their credentials/signing secrets with the newly selected account.** Obtain and record the selected account's own Commercial object IDs. The similarly named product in mocked tests is a fixture, not evidence that a live product exists in the selected account.

## Customer API

Deploy `pc360-commercial-billing/index.ts` as `pc360-commercial-billing`, with gateway JWT verification enabled. Include `shared/core.mjs` and `shared/runtime.ts` in the function bundle. Send the customer's Supabase JWT in `Authorization: Bearer …` and the project publishable key as `apikey`.

All requests are POST JSON with `action` and `org_id`. The server verifies the signed-in confirmed-email user and current manager membership. Client-supplied amounts, tax values, Stripe object IDs, redirects, product IDs and unknown fields are rejected.

| Action | Additional fields | Response |
|---|---|---|
| `status` | None | `enabled`, `eligible`, draft `monthly_pence`, authoritative `subscription_monthly_pence`, `currency`, `vat_pence:0`, actionable `reasons`, subscription status, active flag, paid-until date, cancellation flag, `can_manage_billing`, pending `checkout_request_id`, terms URL/version |
| `checkout` | UUID `request_id`, exact `accepted_terms_version` | `status:'checkout'` with a Stripe-hosted URL, `processing` for a completed checkout awaiting confirmation, or `expired` |
| `portal` | UUID `request_id` | Short-lived Stripe customer billing portal URL (same UUID retries allowed for five minutes; later clicks need a new UUID) |

Generate a request UUID once per checkout and keep it across retries. Reuse the pending `checkout_request_id` from status after reload. A new UUID does not bypass an existing checkout or subscription. For a pending operation, show its checkout_monthly_pence and checkout_terms_version/checkout_terms_url rather than the editable draft price. Expired attempts are no longer offered for resume. A completed checkout awaiting its webhook returns checkout_status=processing and prevents a new purchase. An unknown outcome older than 23 hours returns reconciliation_required instead of a retry loop. A malformed or temporarily unavailable editable draft never hides existing billing management; it only blocks a new purchase with estimate_unavailable. Navigate the browser to the returned URL; returning JSON alone does not send the customer to Checkout. The UI must not mark membership active because the return URL contains `billing=success`.

The exact return origins are fixed in source:

- Success: `https://propertycare360-commercial.onrender.com/?customer=1&billing=success&billing_org=<authorized-org-uuid>`
- Cancel: `https://propertycare360-commercial.onrender.com/?customer=1&billing=cancelled&billing_org=<authorized-org-uuid>`
- Billing portal: `https://propertycare360-commercial.onrender.com/?customer=1&billing=return&billing_org=<authorized-org-uuid>`

The server adds `billing_org` from the business it just authorized, without accepting a client redirect. This preserves context for managers with several businesses. The frontend must select it only if it is among the authenticated user's actual business options, scope the return message to that business, and fetch authoritative billing status. The parameter is never evidence of payment. Existing requests retain their original immutable return URLs when replayed.

### Eligibility

The estimate must be saved to the signed-in manager's business. Its property and appliance quantities must match the recorded portfolio. Make, model and serial number are deliberately not prerequisites. The existing Postgres quote RPC and an independent server calculation must agree. The claim transaction rechecks the persisted draft and portfolio quantities, recomputes the charge and saves the actual property/appliance IDs as the purchased snapshot.

The current calculator prices are preserved, including the £109.84 screenshot and £94 Greyhouse examples. No VAT is added. Specialist-review estimates and unapproved conditional servicing discounts are blocked; the backend never silently replaces a discounted estimate with a higher charge. A paid snapshot does not automatically expand when someone later adds more properties or appliances. Subscription changes require a separate validated amendment flow.

## Database

Applied through Supabase `apply_migration` as `20261211225410_commercial_billing_checkout_and_verified_status`. The exact SQL is stored in `supabase/commercial-migrations/20261211225410_commercial_billing_checkout_and_verified_status.sql`. It targets the Commercial project only; do not apply it to Domestic. Functions and shared dependencies are under `supabase/functions/`; frontend regression tests are under `tests/commercial/`. The SQL creates billing accounts, immutable checkout attempts, event receipts and portal operations. RLS is enabled on every new table. Direct authenticated access is limited to selected billing-status columns for current org managers. No client financial writes are granted.

Mutations consistently acquire locks in business → billing account → attempt order, including foreign-key locks. Property and appliance rows are locked while the purchased snapshot is validated to prevent concurrent quantity changes. The functions are `SECURITY INVOKER`, with `EXECUTE` revoked from public, anon and authenticated, and granted only to service_role. Checkout claims recheck current manager ownership. They lock the business and billing account before creating the immutable operation. The account stores one active attempt; a second request cannot create a parallel subscription.

Stripe IDs are saved immediately after a confirmed provider response. A lost response or failed save reuses exactly the persisted parameters and stable idempotency key. Unknown creation outcomes older than 23 hours are held for reconciliation rather than retried after Stripe's idempotency retention window. Do not clear an unknown attempt just to unblock the button; first reconcile Stripe's outcome using its original request information.

## Server configuration

Use Supabase Edge Function secrets/configuration. Never paste secret values into a public file, frontend, report or chat. Default to `PC360_BILLING_ENABLED=false` and `PC360_BILLING_SANDBOX_VERIFIED=false`.

| Variable | Value/purpose |
|---|---|
| `PC360_BILLING_ENABLED` | `false` until the release checks below pass |
| `PC360_BILLING_SANDBOX_VERIFIED` | `false` until an actual end-to-end sandbox flow passes; mocked tests do not qualify |
| `PC360_BILLING_TAX_MODE` | `none`, as confirmed by Adam on 11 December 2026 |
| `PC360_STRIPE_ACCOUNT_ID` | Selected live account `acct_1UMnEtDiULGT2IoB`; configuration pending. Test runs must use their separately selected sandbox account |
| `PC360_STRIPE_LIVEMODE` | `true` for the live account, `false` for a sandbox |
| `PC360_STRIPE_PRODUCT_ID` | Pending: selected account's own Commercial product for the correct mode, with metadata `app=pc360_commercial`; do not reuse the historical account's product |
| `PC360_STRIPE_SECRET_KEY` | Pending: Commercial restricted server key for the selected account and mode; keep it in the secure provider configuration |
| `PC360_STRIPE_WEBHOOK_SECRET` | Pending: exact `whsec_…` signing secret for the Commercial endpoint registered in the selected account and mode |
| `PC360_STRIPE_PORTAL_CONFIGURATION_ID` | Pending: selected account's own Commercial configuration. Enable invoice history/payment-method updates; preserve the current runtime's restrictions on customer/subscription changes and cancellation until approved contract behavior is implemented |
| `PC360_MEMBERSHIP_TERMS_VERSION` | Owner-approved Commercial contract version |
| `PC360_MEMBERSHIP_TERMS_URL` | Published HTTPS terms page on the Commercial website origin |
| `PC360_BILLING_PUBLISHABLE_KEY` | Optional explicit Supabase public key; otherwise the runtime's `SUPABASE_ANON_KEY` is used |

The runtime reads Supabase's existing server-only `SUPABASE_SECRET_KEYS.default` or `SUPABASE_SERVICE_ROLE_KEY`. It does not need a Supabase secret in the browser. Both configured Stripe account identity and product mode are verified before creating hosted sessions.

### Restricted Stripe key: required operations

Use a separate restricted key for Commercial. The following is the exact operation list from `supabase/functions/shared/runtime.ts`; it deliberately uses API operations rather than assuming the labels currently shown in Stripe's key-permission editor.

| Required operation | Purpose |
| --- | --- |
| `GET /v1/account` | Verify the selected Stripe account and whether it can accept charges. |
| `GET /v1/products/{id}` | Verify the Commercial product, its active state, metadata and live/test mode. |
| `POST /v1/checkout/sessions` | Create an authenticated business's subscription checkout with a stable idempotency key. |
| `GET /v1/checkout/sessions/{id}` | Resume or reconcile the existing checkout and validate webhook references. |
| `GET /v1/subscriptions/{id}` | Verify current payment and membership state; the request expands `latest_invoice` and `items.data.price.product`. |
| `GET /v1/invoices/{id}` | Resolve invoice events to the associated subscription. |
| `GET /v1/billing_portal/configurations/{id}` | Verify the approved Commercial customer billing portal settings. |
| `POST /v1/billing_portal/sessions` | Open an owned customer's invoice/payment-method management portal. |

The runtime does not directly create refunds, transfers, payouts, payment intents, products, prices, webhook endpoints or portal configurations. Those are not reasons to grant write access to the application's key. Checkout creates its related customer/subscription/price records internally; verify the restricted key's complete permissions in the sandbox journey, including the expanded resources above, and use Stripe's denied-request details to identify any additional required permission. Do not replace this test with an unrestricted-key assumption.

Webhook signature verification uses the separate endpoint signing secret and Stripe's local cryptographic helper; it does not call an Events API. Store both credentials through the secure Supabase secrets configuration. No credential value belongs in this repository or the customer page.

The frontend and backend accept a Commercial terms page on the exact Render website origin or `https://commercial.propertycare360.co.uk`; publish and verify the chosen URL before configuring it. Payment enablement and sandbox-verification switches remain separate from this allowlist.

## Webhook

Deploy `pc360-commercial-stripe-webhook/index.ts` as `pc360-commercial-stripe-webhook`, with gateway JWT verification disabled and the same shared files. Its URL is:

`https://banoyvyvkbnpbkwktoyo.supabase.co/functions/v1/pc360-commercial-stripe-webhook`

Use snapshot events and pin the endpoint API version to `2026-11-18.endive`, matching Stripe SDK `23.3.0`. Register these events:

- `checkout.session.completed`
- `checkout.session.expired`
- `checkout.session.async_payment_succeeded`
- `checkout.session.async_payment_failed`
- `customer.subscription.created`
- `customer.subscription.updated`
- `customer.subscription.deleted`
- `invoice.paid`
- `invoice.payment_failed`
- `invoice.updated`
- `invoice.voided`
- `invoice.marked_uncollectible`

The handler uses Stripe's official asynchronous signature helper on the raw body, with a five-minute timestamp tolerance. A wrong signature, account, mode, org/attempt reference, product, price, currency, tax or customer is rejected. No unsigned payload can activate membership.

The handler retrieves the current subscription and current invoice. A snapshot is applied with a compare-and-set database version; a concurrent update forces another Stripe retrieval. Event receipt and state update happen in the same transaction. This handles duplicate and old events and a webhook arriving before the checkout API response is stored. Only an active subscription with a fully paid current-period invoice activates membership, and `paid_until` must still be in the future. A URL redirect or `checkout.session.completed` alone cannot activate it.

Turning checkout off does not turn the webhook or existing-customer billing management off. Existing subscriptions keep synchronizing after an emergency disablement, and customers can still access invoices/update payment methods while the account/key/portal configuration remain usable. Refunds, disputes, negotiated amendments and the operational call-out/service entitlements require explicit business workflows and are not silently inferred from a billing flag.

## Validation performed

Run the production-core tests using:

```sh
node --test supabase/functions/tests/commercial-billing.test.mjs tests/commercial/*.test.mjs
```

The backend suite now contains 40 tests covering price examples, strict quantity schema, authorization and cross-business denial, disabled/missing configuration, key/account mode mismatch, client amount injection, saved-estimate and portfolio checks, terms, no VAT, retries, response/save timeouts, the 23-hour reconciliation bound, concurrent requests, resume after reload, completed requests, origin and signature rejection, duplicate/older/CAS events, current paid period, webhook-before-save and customer billing portal ownership. The subscribed monthly amount comes from the immutable attempt linked to the stored current subscription and account, so changing or corrupting the editable draft cannot alter the displayed subscribed price. If that linkage cannot be verified, the amount is null rather than inferred from the draft. The complete 12 December website/portal/backend release ran 135 automated tests successfully.

The actual schema was subsequently applied by the deployment task. `docs/commercial/tests/billing-database-regression.sql` passed against the Commercial database using temporary fixtures and local role changes inside one transaction, followed by ROLLBACK. This verified real grants, RLS/column access, manager/viewer/foreign/anonymous isolation, price validation, immutable request replay, duplicate claim prevention, expiry, webhook-before-save ordering, event deduplication/CAS, stale-attempt isolation and customer-bound portal claims. It did not run two independent database sessions concurrently; concurrency lock structure was reviewed statically.

The adapter calls the pinned Stripe signature SDK; the unit suite mocks that external SDK boundary. It is not a real Stripe sandbox payment test. No test account, real customer password, live card or payment was used.

## Final release checks

Before enabling collection:

1. Approve and publish Commercial-specific membership terms, including commitment/cancellation, annual allowance reset, service and attendance scope, eligibility, price changes, refund handling and contact/privacy information. Do not substitute Domestic terms or invent a labour promise.
2. Connect a Stripe sandbox and use a separate Supabase test project/isolated test deployment. Do not mix sandbox billing rows with live org billing rows.
3. Apply schema and test real database grants, row isolation, manager-only reads, amount recomputation, duplicate checkout claims, CAS and event idempotency inside rollback transactions.
4. Configure sandbox keys, product, webhook, terms and a billing portal configuration. Verify no plan/quantity changes are exposed without the validated Commercial amendment flow; configure cancellation consistently with the approved contract.
5. Complete sandbox checkout with a fresh account, repeat the button, close/reopen, cancel, fail/require authentication, retry, return after payment and replay webhooks. Verify an expired one-hour session can be restarted while an unknown outcome is not duplicated.
6. Verify payment-method update, invoice access, cancellation and webhook delivery failures. Check mobile Safari/in-app browser and ordinary browser session persistence.
7. Configure Commercial's own live product, portal configuration, restricted key and registered endpoint in the selected account `acct_1UMnEtDiULGT2IoB`. Verify the account ID and each object's live mode; do not reuse the historical account's objects. Set sandbox verification and enablement true only after reviewing the genuine sandbox result and remaining release checks. Confirm the final payable amount/no-VAT wording in Stripe and the portal before exposing the public pay CTA.

## Primary implementation references

- Stripe SDK release: https://github.com/stripe/stripe-node/releases/tag/v23.3.0
- SDK API version: https://github.com/stripe/stripe-node/blob/v23.3.0/src/apiVersion.ts
- Hosted Checkout API: https://docs.stripe.com/api/checkout/sessions/create
- Webhook signatures, retries and duplicates: https://docs.stripe.com/webhooks
- Invoice subscription reference: https://docs.stripe.com/api/invoices/object?query=parent
- Supabase Stripe webhook example: https://supabase.com/docs/guides/functions/examples/stripe-webhooks
- Supabase per-request auth/RLS: https://supabase.com/docs/guides/functions/auth-legacy-jwt
- Supabase current changelog reviewed: https://supabase.com/changelog.md
