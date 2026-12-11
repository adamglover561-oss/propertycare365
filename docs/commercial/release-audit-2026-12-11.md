# Property Care 360 Commercial — release and customer journey audit

11 December 2026, Europe/London. Owner: Adam Glover.

## Release decision

The Commercial website and portal improvements are ready for use, with subscription collection deliberately disabled. The estimate, account, portfolio and service-record journeys were reviewed and corrected. The Stripe integration is implemented, its database migration has been applied, and both Edge Functions are deployed. **This is not yet a verified paid-membership launch.**

The remaining payment blockers are the Commercial Stripe server key and webhook signing secret, approved Commercial terms, and a real sandbox payment/webhook exercise. A connected Stripe management app does not provide the application's server key. No key was copied into the browser, repository or report. No live charge or subscription was created by this task.

## Customer-facing changes

| Area | Result |
| --- | --- |
| Commercial identity | Domestic teal/navy palette retained, with a permanent Commercial identifier and separate Domestic link. |
| Estimate continuation | One main Continue button immediately beneath the estimate, before the FAQs. Copy and print controls remain nearby. |
| VAT | Public estimates, copied estimates and payment code use no added VAT, as Adam confirmed. |
| Multiple appliances | One property can contain multiple gas, LPG, oil and cylinder records. Six gas boilers on one property were verified in the database. |
| Technical details later | Make, model and serial number may remain blank at setup; records can be completed later. They are not payment prerequisites. |
| Public estimate recovery | Validated incoming estimates, 24-hour session draft recovery, clear invalid-input feedback and an Undo action for replacing a selection with an example. |
| Account estimate editing | Managers can edit their estimate within the portal without leaving the signed-in account. Modified/new-tab navigation retains normal browser behavior. |
| Sign-in resilience | Ordinary data/network errors no longer sign the customer out. Account-loading failure offers a retry. Invalid sessions are verified before being cleared. |
| Property corrections | Managers can edit property name/address label and postcode. Saves check the original values to avoid silently overwriting another edit. |
| Customer records | Certificate download responses are ignored after the user/business context changes. Existing certificate upload/retry paths were reviewed. |
| Engineer diary | Assigned engineers can view existing private job photographs. Existing storage upload permissions were not expanded. |
| Payment display | Pending checkout shows its original immutable amount. Existing membership shows the subscribed amount, not a later editable estimate. |
| Multiple businesses | Payment-return links identify the authorized business. The portal selects it only from the signed-in account's actual business list. A return link never proves payment. |
| Portfolio changes | Adding an appliance refreshes payment eligibility. Editing a paid customer's estimate does not automatically amend their purchased subscription. |

## Payment implementation

New checkout requires a verified manager, a saved estimate, matching actual property/appliance counts, an independently calculated server price and accepted Commercial terms. Client-supplied amounts or Stripe identifiers are rejected. Special-review sites and unapproved conditional discounts cannot silently become paid standard subscriptions.

Each checkout starts with a durable database claim and immutable purchased portfolio snapshot. Repeated requests reuse the same operation and Stripe idempotency key. A second concurrent request cannot create a parallel subscription for the business. A confirmed expired session can be replaced; an old unknown outcome requires reconciliation instead of risking a second charge.

The webhook uses the official Stripe signature helper and verifies account, mode, customer, product, amount, currency and zero-tax conditions. It retrieves current subscription/invoice state and uses event deduplication with compare-and-set updates. Membership requires an active subscription with a fully paid current-period invoice. Redirects and Checkout completion alone cannot activate it.

Customer billing management is separate from new-payment enablement. Once configured for an existing subscription, it can expose invoices and payment-method updates even when new checkout is disabled. Subscription changes and cancellation are not enabled in the billing portal pending the actual Commercial contract decisions.

See [billing setup](billing-setup.md) and [launch decisions](launch-decisions.md) for exact configuration and remaining decisions.

## Validation performed

### Automated behavior checks

**110 tests passed** across four suites at the release gate:

- 39 backend tests: pricing, authorization, business isolation, missing configuration, client tampering, terms, zero VAT, idempotent retries, uncertain outcomes, expiry, current paid period, duplicate/stale webhooks and business-bound return URLs.
- 18 payment UI tests: consent, loading/stale prices, disabled checkout, resume amounts, duplicate clicks, unsafe redirects, changed user/business context and authoritative subscribed prices.
- 31 portal tests: estimate navigation, preserved edits, session/network failures, disabled-control handling, stale database responses and billing recovery when a draft cannot be read.
- 22 property/photo tests: permitted fields, optimistic saves, rejected/zero-row updates, changed users/businesses, cancellation, refresh-after-save outcomes and read-only engineer photos.

The backend tests mock external Stripe adapters. They do not count as a real sandbox charge or actual signature-delivery test. The portal tests exercise production function bodies with controlled DOM/auth adapters; they are not a physical iPhone test.

### Real database regression checks

Two fixture suites ran against Commercial Supabase project `banoyvyvkbnpbkwktoyo` inside transactions that ended with `ROLLBACK`. No customer jobs, invitations or email events were generated. The billing suite's follow-up query confirmed zero residual fixture users, businesses or billing records.

Verified real grants, row-level security, manager/viewer/foreign-business/anonymous isolation, service-only payment mutations, permitted status columns, optional appliance details, exact prices, immutable request replay, duplicate claim prevention, expiry, webhook-before-API-save ordering, stale-attempt rejection, event deduplication and compare-and-set conflicts.

The snapshot lock order was reviewed and sequential conflicting claims were tested. This was not a two-session load or concurrency stress test.

### Live public checks

- Homepage, pricing, portal, branding assets, manifest, service worker and linked privacy page returned successfully.
- Browser-calculated four properties with one gas boiler, one oil boiler, two cylinders and ten shared call-outs: **£109.84/month**, no VAT added.
- Browser confirmed the Continue button beneath the estimate and before the FAQs.
- Browser confirmed the same selection and price reached the portal, which completed loading to its sign-in screen. After the portal deployment, reloading retained the incoming estimate; Change estimate returned the four properties and £109.84 to the calculator.
- Browser also loaded the three-property example, refreshed the page, and used Undo example to recover the original four-property £109.84 estimate.
- Public calculator event-handler checks covered invalid quantities, bulk additions, example replacement/Undo, refresh recovery and keyboard focus after removing a property.
- Customer billing endpoint denied an unauthenticated request with HTTP 401. Its allowed-origin preflight succeeded; a foreign-origin preflight was denied with HTTP 403.
- An unsigned request to the unconfigured webhook returned HTTP 503 without changing membership. This demonstrates a closed configuration boundary, not a successful signed webhook.

### Database advisors

After applying the billing migration, security and health checks completed without warning or critical findings. Four existing performance findings concern multiple permissive policies on the jobs, business and property tables. These are not evidence of a data leak; their policies were left intact rather than changed solely to silence a performance advisory.

## Notifications

The fault-alert and staff-invitation system had been disabled. The sender domain, existing credential, deployed worker, permitted recipient binding and every-minute schedule were checked. There were no queued messages at activation. Sending was enabled under the owner's existing instruction to make the Commercial workflow operational.

No test email was sent during this audit, so inbox receipt and delivery/bounce handling remain unverified. The worker currently covers new-fault administrator alerts and staff invitations. It does not provide customer job-status, engineer-assignment or membership-payment email automation. Saved requests remain explicitly distinct from arranged attendance.

See [notification audit](notification-audit.md) for capacity and failure/reconciliation limits.

## Competitive review

Official Fixflo guidance emphasizes a guided reporting sequence, property/contact context, relevant media and clear submission confirmation. Active Housing describes connected onboarding, repairs, payments and case visibility. Help U Property describes portfolio status and clear quoted job costs. These are useful product patterns, not independent proof of their service quality.

The changes here prioritize a clear next step, preserved customer information, optional technical details and trustworthy price/status displays. **No claim that PC360 is better than every competitor is justified by this audit.** A working paid onboarding journey and evidence from real customer use are the next standards to meet.

Sources reviewed:

- https://help.fixflo.com/support/solutions/articles/61000256290-how-does-an-occupier-report-an-issue-
- https://www.activehousing.co.uk/resident-experience-platform/
- https://helpuproperty.co.uk/

## Remaining work, in priority order

1. Securely configure the Commercial Stripe key, register the matching webhook and store its signing secret.
2. Resolve and publish Commercial-specific membership terms; do not reuse Domestic terms or invent a labour/response-time promise.
3. Complete real sandbox success, cancellation, failure, authentication, retry, webhook replay and billing-management journeys in an isolated environment. Enable live collection only after passing.
4. Exercise account verification, restored sessions, return from Stripe and the installed launcher on a physical iPhone/Safari and the in-app browser used in the supplied screenshots.
5. Perform one explicitly authorized fault/invitation delivery test and verify actual inbox receipt, then add operational reconciliation for failed/unknown delivery states.
6. Finish the explicit amendment/cancellation and annual service/call-out entitlement workflows before treating payment status as complete service administration. A paid snapshot must not expand merely because a property is added.
7. Add large-history navigation beyond the current 200 recent jobs/100 certificates and improve a dedicated printable portfolio summary as customer scale justifies it.

## Deployment record

- Website branch: `feature/pc360-commercial-website`, commit `f62137601019ab9d7930caaa8ca95ffed2d266f2`, Render deployment `dep-dce7r0c9v7es73a3qhj0`, verified live.
- Portal branch: `feature/pc360-commercial-production`, application commit `0ea0d7410759c7d598f058f6084b61693ca4c108`, Render deployment `dep-dce83ot9fdbs73e5uhg0`, verified live at 23:06 GMT. The served HTML matched the committed release byte for byte. A later documentation-only commit records the verification without changing deployed application code.
- Applied database migration: `20261211225410_commercial_billing_checkout_and_verified_status`.
- Edge Functions: `pc360-commercial-billing` version 2 (JWT gateway required), `pc360-commercial-stripe-webhook` version 2 (own signature verification). Both ACTIVE; payment-collection flags remain false.
- Domestic deployment and Domestic billing products were not modified by this release.
