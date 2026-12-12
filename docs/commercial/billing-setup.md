# Commercial subscription checkout

## Current status

Updated 12 December 2026. Both production Commercial functions are **ACTIVE at version 4**, published from commit `cf34f261a701c4ce359146f7c8ff7347bc982267`. The Commercial website and portal checkout-navigation changes remain published; payment collection remains disabled. The original navigation release passed 135 automated tests and its public £94/month calculator-to-sign-in handoff was verified in the browser. The follow-on billing hardening passed **153 portal/backend tests**, including 61 backend tests. See the [12 December release record](release-2026-12-12.md) for the distinct releases and verification limits.

The integration is implemented and tested with mocked Stripe/database adapters and real transactional database regression tests. It is **disabled by default**. The code releases themselves created no charges, subscriptions, registered webhook endpoints or Stripe secrets; the later staging-only configuration is recorded below. After version 4 production deployment, anonymous billing returned 401, cross-origin preflight returned 403, and the unsigned webhook returned 503 `webhook_unconfigured`. Missing production payment credentials still permit authenticated membership readiness/status and the exact production-origin preflight; they do not permit provider operations.

**Authoritative Stripe account decision, 12 December 2026:** Adam explicitly approved using the existing Property Care 360 Stripe account for Commercial too. The selected live account is **`acct_1UMnEtDiULGT2IoB`**, the existing account associated with `propertycare360.co.uk`. This supersedes the earlier choice of the other connected account. Use this exact account ID for all future Commercial live setup, even when connector display names are similar.

Commercial still uses its separate Supabase project `banoyvyvkbnpbkwktoyo`, portal and billing handlers. Its live and separate test-mode products are verified in `acct_1UMnEtDiULGT2IoB`, and its dedicated non-default live portal configuration is created and installed. Staging now has a restricted test key, registered test webhook/signing secret and dedicated test portal binding; real runtime/payment verification remains pending. Production's live key and registered webhook/signing secret remain absent. The first-created live shared account default was neutralised following explicit owner approval and verified by API readback; it still exists as an active default. Both environments explicitly keep checkout disabled and sandbox verification false. No existing customers, subscriptions or transactions were changed.

The first actual staging journey is paused at customer sign-in after two observed UI failures. A combined Auth-log read for 11:54–12:00 UTC independently confirmed two HTTP 400 `invalid_credentials` entries. No post-login property or payment test has run. See the [staging diagnostic and worksheet](staging-billing-preparation-2026-12-12.md).

### Verified Stripe objects in the selected account

| Mode | Product | Default price | Purpose |
| --- | --- | --- | --- |
| Live | `prod_VnMfE1LU9CTEn3` — **Property Care 360 Commercial Membership** | `price_1UllwaDiULGT2IoB1vI8mlCG`, £29 GBP/month, lookup `pc360_commercial_software_monthly` | Software-only starting rate; no included servicing or call-outs. |
| Test | `prod_VnN9h6oMYYGxo4` — **Property Care 360 Commercial - Sandbox Test** | `price_1UlmPNDiULGT2IoBAB0cjfpr`, £94 GBP/month | Test fixture only. The dashboard showed test mode with no real transactions. |

Both products have verified metadata `app=pc360_commercial`. The live default price description is exactly: “Software-only starting plan: up to 25 properties, no included servicing or call-outs. Calculated portfolios use their own checkout amount.” The default prices were added as part of dashboard product creation. **Runtime checkout must continue calculating an inline price from the saved portfolio; neither default price replaces that amount.** In particular, the live £29 default must never be substituted for the £94 serviced portfolio.

Test mode uses the **same account ID `acct_1UMnEtDiULGT2IoB` with separate test-mode objects and keys**, not the historical account or live product. [Verified test product](https://dashboard.stripe.com/acct_1UMnEtDiULGT2IoB/test/products/prod_VnN9h6oMYYGxo4). No Checkout Session, subscription or payment was created during this setup. A real Stripe test payment and signed webhook round trip remain outstanding.

### Live portal configurations and verified default neutralisation

The selected live account initially returned an empty configuration list. Creating the first profile caused Stripe to assign it as the account default automatically. A second dedicated profile is now used explicitly by Commercial:

| Configuration | Observed state | Usage |
| --- | --- | --- |
| `bpc_1UlmeBDiULGT2IoBnOyCU2ch` | Active, live, `is_default:true` | Neutralised: all six feature blocks and login disabled; headline and default return URL are null. |
| `bpc_1UlmlJDiULGT2IoB20PwJiPr` | Active, live, `is_default:false` | Dedicated Commercial profile, installed as production `PC360_STRIPE_PORTAL_CONFIGURATION_ID`. |

The dedicated profile permits invoice history and payment-method updates only. Customer updates, subscription cancellation, subscription updates, subscription pause and the login page are disabled. Readback verified metadata `app=pc360_commercial`, `environment=production`, `purpose=explicit_commercial_configuration`, a Commercial billing headline and the Commercial portal return destination `https://propertycare360-commercial.onrender.com/?customer=1`.

**Commercial policy overrides are still required before activating the portal.** The dedicated profile has no explicit Commercial `business_profile.terms_of_service_url` or `business_profile.privacy_policy_url`, so it inherits the account's Domestic policy destinations. The observed owner Dashboard privacy field also points to terms. Publish the appropriate approved Commercial terms and privacy documents, then set both URLs explicitly on the dedicated Commercial profile. Do not change the Domestic account-wide policy values to solve this.

Initial API attempts to deactivate or neutralise the first/default profile failed with Stripe 400. Automatic approval review initially blocked the Dashboard save because the shared-default change could affect Domestic billing pages. The owner subsequently gave explicit approval. After fresh verification of the correct profile, all seven action checkboxes and the empty headline/return fields, **Dashboard Save succeeded**.

API readback confirmed `customer_update`, `invoice_history`, `payment_method_update`, `subscription_cancel`, `subscription_update` and `subscription_pause` are all disabled on that default; login is disabled, `headline` is null and `default_return_url` is null. Its name and metadata remain unchanged for audit. This is **neutralisation**, not archival or deletion, and it does not restore the original zero-configuration state. Separate readback confirmed the dedicated Commercial profile and its production binding are unchanged. Account-wide public policy settings were not changed, and no customer session, subscription or charge was created.

No configuration that existed before this setup was overwritten, and no existing customers, subscriptions or transactions were changed. The dedicated live profile was created through an existing authorized management connection; compatibility with the application's eventual restricted live key still needs provider verification. No customer portal session or payment was created. The separate test profiles and staging binding are recorded below.

### Test portal profiles and verified staging binding

Stripe test-mode Dashboard readback on 12 December confirmed neutral default **`bpc_1UloocDiULGT2IoBWOnXme1I`** with all customer-action features and public login disabled, and empty headline/return fields. The dedicated saved profile is **`bpc_1Ulop7DiULGT2IoBegMqmkjf`**, named **PC360 Commercial - staging dedicated**. Its post-save UI readback enables invoice history and payment-method updates; customer updates, cancellation, plan switching, quantity changes and pause are disabled. Public login was never activated. Its headline is **Property Care 360 Commercial test billing — no real payments**, with return URL `https://propertycare360-business-testing.onrender.com/business-preview/billing/?customer=1`.

Staging `PC360_STRIPE_PORTAL_CONFIGURATION_ID` was installed as the dedicated ID, with metadata-only readback at **11:54:58.998 UTC** verifying digest `96f6f122d33594a4cbe4c7d7c384c2e78f54f5e8652e1c3a8f0c085b24dc6163`. The same readback confirmed staging enablement/verification false, bootstrap true, live mode false, and the previously recorded restricted-key/signing-secret digests. Production enablement/verification/bootstrap remain false, with no live runtime key or webhook secret. UI configuration and stored binding do not prove the restricted key can retrieve that profile or open a customer session; the real test remains required.

### Historical account objects — do not reuse

The former account `acct_1UPHodRZOLvyIAJG`, its product `pc360_commercial_membership`, and portal configuration `bpc_1UlccNRZOLvyIAJGEx3xjsX0` are historical references only. **Do not use those objects or their credentials/signing secrets with the selected account.** The similarly named product in mocked tests is a fixture; the verified live and test product IDs are recorded above.

## Customer API

Deploy `pc360-commercial-billing/index.ts` as `pc360-commercial-billing`, with gateway JWT verification enabled. Include `shared/core.mjs` and `shared/runtime.ts` in the function bundle. Send the customer's Supabase JWT in `Authorization: Bearer …` and the project publishable key as `apikey`.

All requests are POST JSON with `action` and `org_id`. The server verifies the signed-in confirmed-email user and current manager membership. Client-supplied amounts, tax values, Stripe object IDs, redirects, product IDs and unknown fields are rejected.

| Action | Additional fields | Response |
|---|---|---|
| `status` | None | `enabled`, `eligible`, draft `monthly_pence`, authoritative `subscription_monthly_pence`, `currency`, `vat_pence:0`, actionable `reasons`, subscription status, active flag, paid-until date, cancellation flag, `can_manage_billing`, pending `checkout_request_id`, terms URL/version |
| `checkout` | UUID `request_id`, exact `accepted_terms_version` | `status:'checkout'` with a Stripe-hosted URL, `processing` for a completed checkout awaiting confirmation, or `expired` |
| `portal` | UUID `request_id` | Short-lived Stripe customer billing portal URL (same UUID retries allowed for five minutes; later clicks need a new UUID) |

Generate a request UUID once per checkout and keep it across retries. Reuse the pending `checkout_request_id` from status after reload. A new UUID does not bypass an existing checkout or subscription. For a pending operation, show its checkout_monthly_pence and checkout_terms_version/checkout_terms_url rather than the editable draft price. Expired attempts are no longer offered for resume. A completed checkout awaiting its webhook returns checkout_status=processing and prevents a new purchase. An unknown outcome older than 23 hours returns reconciliation_required instead of a retry loop. A malformed or temporarily unavailable editable draft never hides existing billing management; it only blocks a new purchase with estimate_unavailable. Navigate the browser to the returned URL; returning JSON alone does not send the customer to Checkout. The UI must not mark membership active because the return URL contains `billing=success`.

The production return destinations are fixed in source:

- Success: `https://propertycare360-commercial.onrender.com/?customer=1&billing=success&billing_org=<authorized-org-uuid>`
- Cancel: `https://propertycare360-commercial.onrender.com/?customer=1&billing=cancelled&billing_org=<authorized-org-uuid>`
- Billing portal: `https://propertycare360-commercial.onrender.com/?customer=1&billing=return&billing_org=<authorized-org-uuid>`

The server adds `billing_org` from the business it just authorized, without accepting a client redirect. This preserves context for managers with several businesses. The frontend must select it only if it is among the authenticated user's actual business options, scope the return message to that business, and fetch authoritative billing status. The parameter is never evidence of payment. Existing requests retain their original immutable return URLs when replayed. The isolated staging destination is fixed separately at `https://propertycare360-business-testing.onrender.com/business-preview/billing/`, with the same query fields and exact-origin restriction.

### Eligibility

The estimate must be saved to the signed-in manager's business. Its property and appliance quantities must match the recorded portfolio. Make, model and serial number are deliberately not prerequisites. The existing Postgres quote RPC and an independent server calculation must agree. The claim transaction rechecks the persisted draft and portfolio quantities, recomputes the charge and saves the actual property/appliance IDs as the purchased snapshot.

The current calculator prices are preserved, including the £109.84 screenshot and £94 Greyhouse examples. No VAT is added. Specialist-review estimates and unapproved conditional servicing discounts are blocked; the backend never silently replaces a discounted estimate with a higher charge. A paid snapshot does not automatically expand when someone later adds more properties or appliances. Subscription changes require a separate validated amendment flow.

## Database

Applied through Supabase `apply_migration` as `20261211225410_commercial_billing_checkout_and_verified_status`. The exact SQL is stored in `supabase/commercial-migrations/20261211225410_commercial_billing_checkout_and_verified_status.sql`. It targets the Commercial project only; do not apply it to Domestic. Functions and shared dependencies are under `supabase/functions/`; frontend regression tests are under `tests/commercial/`. The SQL creates billing accounts, immutable checkout attempts, event receipts and portal operations. RLS is enabled on every new table. Direct authenticated access is limited to selected billing-status columns for current org managers. No client financial writes are granted.

Mutations consistently acquire locks in business → billing account → attempt order, including foreign-key locks. Property and appliance rows are locked while the purchased snapshot is validated to prevent concurrent quantity changes. The functions are `SECURITY INVOKER`, with `EXECUTE` revoked from public, anon and authenticated, and granted only to service_role. Checkout claims recheck current manager ownership. They lock the business and billing account before creating the immutable operation. The account stores one active attempt; a second request cannot create a parallel subscription.

Stripe IDs are saved immediately after a confirmed provider response. A lost response or failed save reuses exactly the persisted parameters and stable idempotency key. Unknown creation outcomes older than 23 hours are held for reconciliation rather than retried after Stripe's idempotency retention window. Do not clear an unknown attempt just to unblock the button; first reconcile Stripe's outcome using its original request information.

The existing isolated staging project `enswcgozxupywqxpvits` now has its prerequisites through migration `20261212091426_commercial_staging_billing_prerequisites`. The exact reviewed SQL was applied in one transaction, then the unchanged billing database regression passed in a separate **BEGIN/ROLLBACK** transaction. A further read confirmed no synthetic users, organisations or new billing/portfolio fixtures remained. Staging billing/webhook functions are ACTIVE version 1 with the reviewed version 4 source. Its test bootstrap option is saved as true, and test credentials plus the dedicated portal binding are now installed, while checkout enablement and verification remain false. See [staging preparation and validation](staging-billing-preparation-2026-12-12.md).

The [isolated testing portal](https://propertycare360-business-testing.onrender.com/business-preview/billing/) and its test-only terms are now published from testing-branch commit `b3655a14ce1153ac1d01d74d8830cd2080b7b075`. Render reported the exact commit LIVE at 09:25:40.395562 UTC on 12 December, and both served files matched their committed bytes. Browser verification confirmed the test notice, £94 example, signed-out estimate summary and reload persistence. No authentication user or payment was created; the authenticated purchase and signed-webhook journey remain pending. Detailed hashes and deployment evidence are in the [release record](release-2026-12-12.md).

## Server configuration

Use Supabase Edge Function secrets/configuration. Never paste secret values into a public file, frontend, report or chat. Default to `PC360_BILLING_ENABLED=false` and `PC360_BILLING_SANDBOX_VERIFIED=false`.

### Saved environment state — 12 December 2026

The initial non-secret configuration writes used an existing authenticated management route and created no new management credentials. A later approved browser workflow created and securely installed the restricted test runtime key and webhook secret in staging. The dedicated test portal binding and both environments' gates were verified by metadata-only readback at 11:54:58.998 UTC. The following are non-secret values or credential-presence states, not secret material.

| Setting | Production `banoyvyvkbnpbkwktoyo` | Staging `enswcgozxupywqxpvits` |
| --- | --- | --- |
| `PC360_BILLING_ENABLED` | `false` | `false` |
| `PC360_BILLING_SANDBOX_VERIFIED` | `false` | `false` |
| `PC360_BILLING_SANDBOX_BOOTSTRAP` | `false` | `true` |
| `PC360_BILLING_TAX_MODE` | `none` | `none` |
| `PC360_STRIPE_ACCOUNT_ID` | `acct_1UMnEtDiULGT2IoB` | `acct_1UMnEtDiULGT2IoB` |
| `PC360_STRIPE_LIVEMODE` | `true` | `false` |
| `PC360_STRIPE_PRODUCT_ID` | `prod_VnMfE1LU9CTEn3` | `prod_VnN9h6oMYYGxo4` |
| `PC360_STRIPE_PORTAL_CONFIGURATION_ID` | `bpc_1UlmlJDiULGT2IoB20PwJiPr`; dedicated non-default live profile, exact expected value verified | `bpc_1Ulop7DiULGT2IoBegMqmkjf`; dedicated test profile, exact expected digest verified |
| `PC360_MEMBERSHIP_TERMS_VERSION` | Not changed; owner-approved terms remain pending | `pc360-commercial-sandbox-test-2026-12-12` |
| `PC360_MEMBERSHIP_TERMS_URL` | Not changed; approved publication remains pending | `https://propertycare360-business-testing.onrender.com/business-preview/billing/terms.html` |
| `PC360_STRIPE_SECRET_KEY` | **Absent** | **Present**; approved restricted test key, saved 11:44:07 UTC |
| `PC360_STRIPE_WEBHOOK_SECRET` | **Absent** | **Present**; registered test endpoint signing secret, saved 11:47:41 UTC |

The production and staging portal settings' expected hashes and the exact false enablement/verification values have been verified. The staging bootstrap flag permits only a correctly configured test environment; it does not enable checkout by itself. A real Stripe test payment and signed webhook proof have not occurred. `status.enabled=true` would report configuration readiness, not a completed provider test; status reads database eligibility without calling Stripe.

### Variable requirements

| Variable | Value/purpose |
|---|---|
| `SUPABASE_URL` | Built-in runtime project URL; do not replace it with a caller-controlled or arbitrary project override. Only the exact production and staging project URLs are allowed. |
| `PC360_BILLING_ENABLED` | Keep production `false` until release checks pass. A separately configured isolated staging deployment can be enabled to perform its actual test. |
| `PC360_BILLING_SANDBOX_BOOTSTRAP` | Saved `false` in production and `true` in staging. `true` is accepted only for `enswcgozxupywqxpvits`, test mode and test keys, permitting the first real test without claiming verification. |
| `PC360_BILLING_SANDBOX_VERIFIED` | `false` until an actual end-to-end test flow passes; mocked tests, schema tests and product creation do not qualify. Production checkout requires this proof. |
| `PC360_BILLING_TAX_MODE` | `none`, as confirmed by Adam on 11 December 2026 |
| `PC360_STRIPE_ACCOUNT_ID` | Saved as `acct_1UMnEtDiULGT2IoB` in both selected live and test-mode contexts. |
| `PC360_STRIPE_LIVEMODE` | Production requires `true` with a live key; isolated staging requires `false` with a test key. Provider operations reject the opposite mode. |
| `PC360_STRIPE_PRODUCT_ID` | Saved live `prod_VnMfE1LU9CTEn3` and test `prod_VnN9h6oMYYGxo4` in their respective projects. Keep each deployment bound to its own mode. |
| `PC360_STRIPE_SECRET_KEY` | Staging restricted test key installed; production live key pending. Keep each in the secure provider configuration for its selected account/mode. |
| `PC360_STRIPE_WEBHOOK_SECRET` | Staging test endpoint signing secret installed; production endpoint/secret pending. Match the exact registered endpoint, account and mode. |
| `PC360_STRIPE_PORTAL_CONFIGURATION_ID` | Production uses `bpc_1UlmlJDiULGT2IoB20PwJiPr`; staging uses dedicated test profile `bpc_1Ulop7DiULGT2IoBegMqmkjf`. Both bindings are verified. Keep subscription-change/cancellation controls disabled until approved behavior is implemented. |
| `PC360_MEMBERSHIP_TERMS_VERSION` | Production requires an owner-approved Commercial contract version. Staging uses saved test-only version `pc360-commercial-sandbox-test-2026-12-12`. |
| `PC360_MEMBERSHIP_TERMS_URL` | Production requires approved published HTTPS terms on an exact trusted Commercial website origin. Staging is configured to its only additional allowed URL, `https://propertycare360-business-testing.onrender.com/business-preview/billing/terms.html`. |
| `PC360_BILLING_PUBLISHABLE_KEY` | Optional explicit Supabase public key; otherwise the runtime's `SUPABASE_ANON_KEY` is used |

The runtime reads Supabase's existing server-only `SUPABASE_SECRET_KEYS.default` or `SUPABASE_SERVICE_ROLE_KEY`. It does not need a Supabase secret in the browser. Both configured Stripe account identity and product mode are verified before creating hosted sessions.

Version 4 binds the configuration and database adapter to the same built-in project URL. Arbitrary origin/project overrides are not supported. Production rejects the bootstrap flag even if sandbox proof is already true. The staging exception never enables live-mode provider operations or changes the verification flag.

### Restricted Stripe key: required operations

**Live key prepared, not created:** the live restricted-key form in the selected account is named **PC360 Commercial Supabase - production**. Its six selected Dashboard permissions are Accounts **Read**, Products **Read**, Subscriptions **Read**, Invoices **Read**, Checkout Sessions **Write**, and Customer Portal **Write**. That form was not submitted; no live key was generated or configured. The separately approved **PC360 Commercial Supabase - staging** test key was created with these six permissions and securely installed only in staging. Scope sufficiency remains unverified until actual Checkout, resume, expanded subscription/invoice and dedicated-portal requests pass. See [staging credential evidence](staging-billing-preparation-2026-12-12.md).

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

The production Stripe registration/signing secret remain pending. The separate active **test** registration `we_1UloldDiULGT2IoBPHGPIHIv` targets `https://enswcgozxupywqxpvits.supabase.co/functions/v1/pc360-commercial-stripe-webhook`, receives the selected account's own events, and has its signing secret securely installed in staging. Registration is not successful-delivery evidence.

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

The handler uses Stripe's official asynchronous signature helper on the raw body, with a five-minute timestamp tolerance. A wrong signature, account or mode is rejected. Ordinary Domestic events are acknowledged and ignored without Commercial database calls. Missing or syntactically invalid Commercial attempt metadata is also ignored after signature/environment validation; a valid but unknown attempt remains retryable with `record_not_ready`. A mismatch in a recognised Commercial org/attempt, product, amount, currency, tax or customer is rejected without billing writes. No unsigned payload can activate membership.

The handler retrieves the current subscription and current invoice. For checkout events, the session and subscription must agree on the exact attempt, subscription ID and customer before any billing mutation. The validated snapshot is applied with a compare-and-set database version captured before the current Stripe retrieval; a concurrent update forces another retrieval. Event receipt and state update happen in the same transaction. A missing session ID is attached only after a successful or duplicate application, allowing a retry to finish an interrupted attachment without weakening the version check. Only an active subscription with a fully paid current-period invoice activates membership, and `paid_until` must still be in the future. A URL redirect or `checkout.session.completed` alone cannot activate it.

Turning checkout off does not turn the webhook or existing-customer billing management off. Existing subscriptions keep synchronizing after an emergency disablement, and customers can still access invoices/update payment methods while the account/key/portal configuration remain usable. Refunds, disputes, negotiated amendments and the operational call-out/service entitlements require explicit business workflows and are not silently inferred from a billing flag.

## Validation performed

Run the production-core tests using:

```sh
node --test supabase/functions/tests/commercial-billing.test.mjs tests/commercial/*.test.mjs
```

The backend suite contains **61 tests** covering price examples, quantity validation, authorization, eligibility, terms, no VAT, retries, concurrency, signed current-payment activation, portal ownership and the fixed production/staging boundaries. New regressions prove Domestic-event isolation, malformed-ID acknowledgement, zero writes for mismatched session/subscription references, and recovery after event-application or session-attachment response loss. The subscribed amount remains tied to the immutable attempt for the stored current subscription, not an editable draft. The original navigation release passed 135 tests; the later version 4 portal/backend run passed **153 tests**. Neither count is a Stripe payment test.

`docs/commercial/tests/billing-database-regression.sql` previously passed against Commercial production and was subsequently run unchanged against the prepared staging database on 12 December. Each run used synthetic fixtures and local role changes inside one transaction followed by ROLLBACK. It verified real grants, RLS/column access, manager/viewer/foreign/anonymous isolation, price validation, immutable request replay, duplicate claim prevention, expiry, event application before session save, event deduplication/CAS, stale-attempt isolation and customer-bound portal claims. Independent staging queries confirmed no fixtures persisted. It did not run two independent database sessions concurrently; concurrency lock structure was reviewed statically.

The adapter calls the pinned Stripe signature SDK; the unit suite mocks that external SDK boundary. It is not a real Stripe test payment. No real customer credentials, live card or Stripe payment was used; temporary database audit identities existed only inside the rolled-back transactions.

## Final release checks

Before enabling collection:

1. Approve the [owner decision draft](membership-owner-decisions-2026-12-12.md), then publish Commercial-specific membership terms covering commitment/cancellation, annual allowances, service/attendance scope, eligibility, amendments, refunds and contacts. The draft contains proposals, not accepted customer terms.
2. Use the published isolated testing portal and existing Supabase `enswcgozxupywqxpvits`. Its public estimate/reload checks and the selected account's test product are complete. Keep test-mode rows outside production and use the test product and credentials.
3. Staging schema and rollback regression are complete; retain their [recorded evidence](staging-billing-preparation-2026-12-12.md). Verify the remaining authenticated sign-in, owner/property registration and purchase workflow.
4. Validate the installed restricted test key, registered webhook/signing secret and dedicated test portal through actual runtime requests, retaining the saved product/mode settings and verified test terms URL. Verify no plan/quantity changes are exposed without the validated Commercial amendment flow; configure cancellation consistently with the approved contract.
5. Complete sandbox checkout with a fresh account, repeat the button, close/reopen, cancel, fail/require authentication, retry, return after payment and replay webhooks. Verify an expired one-hour session can be restarted while an unknown outcome is not duplicated.
6. Verify payment-method update, invoice access, cancellation and webhook delivery failures. Check mobile Safari/in-app browser and ordinary browser session persistence.
7. Preserve the neutralised shared default, set explicit approved Commercial terms/privacy URLs on the dedicated profile, verify that profile with the runtime restricted key, and complete the live key and registered endpoint in `acct_1UMnEtDiULGT2IoB`. Do not edit Domestic global policy links or reuse the first/default, historical-account or test-mode configuration for Commercial's runtime binding. Set production sandbox verification and enablement true only after reviewing the genuine test result and remaining release checks. Confirm the calculated amount/no-VAT wording in Stripe and the portal before exposing the public pay CTA.

## Primary implementation references

- Stripe SDK release: https://github.com/stripe/stripe-node/releases/tag/v23.3.0
- SDK API version: https://github.com/stripe/stripe-node/blob/v23.3.0/src/apiVersion.ts
- Hosted Checkout API: https://docs.stripe.com/api/checkout/sessions/create
- Webhook signatures, retries and duplicates: https://docs.stripe.com/webhooks
- Invoice subscription reference: https://docs.stripe.com/api/invoices/object?query=parent
- Supabase Stripe webhook example: https://supabase.com/docs/guides/functions/examples/stripe-webhooks
- Supabase per-request auth/RLS: https://supabase.com/docs/guides/functions/auth-legacy-jwt
- Supabase current changelog reviewed: https://supabase.com/changelog.md
