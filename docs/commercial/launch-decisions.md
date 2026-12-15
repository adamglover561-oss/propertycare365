# Commercial paid-membership launch decisions

Prepared for Adam Glover on 11 December 2026; updated 12 December 2026 with the explicit Stripe account decision and published release. This is an owner decision record, not published customer terms or an accepted contract.

## Current Cornwall pilot fees from 13 December 2026

The monthly platform fee is £14.99 for 1–5 properties, £24.99 for 6–15 and £29 for 16–25. The standard one-property example with six annual gas services and five daytime call-outs is £14.99 + (6 × £80 + 5 × £60) / 12 = **£79.99 per month**. The four-property example with one gas boiler, one oil boiler, two cylinders and ten call-outs is £95.83 after rounding up to whole pennies.

The £94 amount below was based on the original £29 fee. Keep signed terms and earlier individual quotes separate. Check the current portfolio calculation before issuing a new offer. Do not use a Stripe default product price as a calculated quote.

## Stripe account decision — 12 December 2026

Adam explicitly approved: "Use the existing Property Care 360 Stripe account for Commercial too". The selected live account is **`acct_1UMnEtDiULGT2IoB`**, associated with the current `propertycare360.co.uk` business. This supersedes all earlier selection of `acct_1UPHodRZOLvyIAJG` for Commercial.

Commercial now has its own live product `prod_VnMfE1LU9CTEn3`, **Property Care 360 Commercial Membership**, and a separate test-mode product `prod_VnN9h6oMYYGxo4`, **Property Care 360 Commercial - Sandbox Test**, inside the selected account. Both have metadata `app=pc360_commercial`. Their account/product/mode settings are saved in the separate production and staging environments. Dedicated live portal profile `bpc_1UlmlJDiULGT2IoB20PwJiPr` and dedicated test profile `bpc_1Ulop7DiULGT2IoBegMqmkjf` are installed in their respective environments. Staging has its restricted test key and registered webhook/signing secret; live credentials and live webhook registration remain pending. The former account's product `pc360_commercial_membership` and portal configuration `bpc_1UlccNRZOLvyIAJGEx3xjsX0` are historical and **must not be reused**; the stale binding was cleared before installing the dedicated live profile. No existing customers, subscriptions or transactions were changed. These setup steps do not enable payment collection or prove a payment.

**Shared-account cleanup completed:** after explicit owner approval, the Dashboard save neutralised first-created default `bpc_1UlmeBDiULGT2IoBnOyCU2ch`. API readback confirms all six feature blocks and login disabled, with headline/default return URL null. The profile remains active, live and default; it was not archived/deleted and the original zero-configuration state was not restored. Its name/metadata remain for audit. Dedicated Commercial profile `bpc_1UlmlJDiULGT2IoB20PwJiPr` and its production binding remain unchanged. Account-wide public policy settings, customers, subscriptions and transactions were not changed. The earlier failed attempts and completed verification are recorded in [billing setup](billing-setup.md).

The live default price `price_1UllwaDiULGT2IoB1vI8mlCG` is £29 GBP/month, lookup `pc360_commercial_software_monthly`, for software-only starting plans. Its exact description is “Software-only starting plan: up to 25 properties, no included servicing or call-outs. Calculated portfolios use their own checkout amount.” The separate test default price `price_1UlmPNDiULGT2IoBAB0cjfpr` is a £94 GBP/month fixture. **Both environments must use the server-calculated inline checkout amount for the selected portfolio.** The £29 default never replaces a serviced portfolio's £94 or other calculated price.

## Confirmed for the implementation

- No VAT is added.
- Multiple appliances can belong to one property.
- Make/model/serial details can be supplied later.
- Monthly price depends on the saved property/appliance portfolio, selected annual servicing and the shared call-out allowance.
- Historical reference estimates before 13 December were £94/month for one property with six gas boilers and five calls; £109.84/month for the four-property example with gas/oil/two cylinders and ten calls.
- Parts, repairs, extra labour, landlord gas safety checks and out-of-hours work are not silently added to the package.
- Commercial is currently a Cornwall pilot. Unusual sites/appliances and locations outside the supported area require review.

## Decisions needed before customers agree and pay

The [owner review draft](membership-owner-decisions-2026-12-12.md) proposes concrete positions for the seven decisions below. Those recommendations have not been approved and are not published customer terms.

| Decision | Proposed owner review position | Why it matters |
| --- | --- | --- |
| Commitment and cancellation | Review an initial 12-month commercial membership paid monthly, with cancellation and renewal rules stated clearly before payment. This is a proposal, not an approved term. | Annual servicing and call-outs can be used before twelve monthly instalments have funded them. An unrestricted monthly cancellation promise needs different economics. |
| Included attendance/labour | Confirm exactly what the selected call-out includes. Do not import either the Domestic 'first hour' or '30 minutes assessment' wording without deciding the Commercial scope. | This is a material customer promise and currently inconsistent historical Domestic wording must not enter this contract. |
| Annual allowances and service dates | Decide whether allowances reset on the membership anniversary, whether any carry over, and when the first annual service becomes bookable. | The payment integration must be matched by an operational service/call-out ledger. |
| Amendments | Confirm how additional properties/appliances are priced and when changes take effect. Current implementation preserves the purchased snapshot and asks for an amendment. | Adding a property in the portal must not create free extra cover or an unexplained charge. |
| Grouped discounts | Approve the exact eligibility and application process for the existing conditional 5%/10% illustrative servicing discounts. | Current checkout blocks an unapproved discount rather than charging a higher amount than shown. |
| Cylinder servicing | Confirm the currently illustrated £90 standard cylinder service rate as final for paid memberships. | Earlier business discussion described this rate as tentative. |
| Refunds, failures and complaints | Review how cancellation/refunds, failed instalments, renewal changes and complaints are handled. | Billing UI and service status must follow the actual Commercial agreement. |

## Secure technical setup still required

Selected shared Stripe account: `acct_1UMnEtDiULGT2IoB`, with the distinct live/test products recorded above. Production's dedicated live portal ID is installed and its exact expected value verified, with invoice history/payment-method updates enabled and customer/subscription changes, pause, cancellation and login disabled. The dedicated test profile is also saved and bound to staging, with the same limited customer actions confirmed by post-save UI readback. Neutral test default `bpc_1UloocDiULGT2IoBWOnXme1I` has all actions/login disabled and empty headline/return fields. Runtime restricted-key compatibility and the actual payment/delivery/portal journey remain **unverified**. Test mode uses this same account ID with separate keys and objects; never copy live or historical-account objects into staging.

The dedicated live portal also needs explicit approved Commercial terms and privacy URLs before activation. Its unset policy overrides currently inherit Domestic account links, and the observed owner Dashboard privacy field also points to terms. Set `business_profile.terms_of_service_url` and `business_profile.privacy_policy_url` on the dedicated live Commercial configuration after publishing the correct documents; do not change Domestic global policy settings. The test-only profile and fixture terms do not approve a customer contract.

Production has no Commercial Stripe server API key configured. The **PC360 Commercial Supabase - production** restricted-key form was prepared with Accounts Read, Products Read, Subscriptions Read, Invoices Read, Checkout Sessions Write and Customer Portal Write, but **not submitted**; no live key was generated. After action-time approval, the separate **PC360 Commercial Supabase - staging** restricted test key with those six permissions was securely installed at 11:44:07 UTC on 12 December. Active test webhook `we_1UloldDiULGT2IoBPHGPIHIv` receives the twelve reviewed own-account snapshot events at `2026-11-18.endive`; its signing secret was securely installed at 11:47:41 UTC. Only staging has these credentials. Exact variables, permissions, endpoint and digest evidence are in [billing setup](billing-setup.md) and [staging preparation](staging-billing-preparation-2026-12-12.md).

An actual Stripe sandbox journey remains required. Mocked tests and database regressions are useful evidence but cannot establish that a real customer's payment will settle and activate the correct membership.

The initial staging browser journey remains at customer sign-in after two UI failures. A combined Auth-log read for 11:54–12:00 UTC independently confirmed two HTTP 400 `invalid_credentials` entries. No post-login property or payment test has run, and no third automatic retry or Auth bypass was used. Continue through ordinary secure sign-in or user-controlled recovery; preserve the existing confirmed identity and test portfolio.

Metadata-only readback at 11:54:58.998 UTC confirmed both environments retain `PC360_BILLING_ENABLED=false` and `PC360_BILLING_SANDBOX_VERIFIED=false`. Production retains bootstrap false and no live server key/webhook secret. Staging retains bootstrap true, test mode, its two saved credential digests, test-only terms version `pc360-commercial-sandbox-test-2026-12-12`, and the exact dedicated test portal binding. The bootstrap option cannot enable checkout by itself; production still requires proof, live mode and live credentials. Do not change production switches merely to make a payment button appear. `status.enabled=true` would not prove Stripe connectivity or payment. The accepted configuration evidence is recorded in [billing setup](billing-setup.md).

Staging migration `20261212091426_commercial_staging_billing_prerequisites` is applied to `enswcgozxupywqxpvits`, and the billing database regression passed with all synthetic fixtures rolled back. Both staging billing functions are ACTIVE version 1 using the reviewed production version 4 source; their separate test credentials and portal binding are now installed. The isolated testing portal is LIVE from `b3655a14ce1153ac1d01d74d8830cd2080b7b075`; browser checks verified its test notice, £94 estimate, signed-out summary and reload persistence. No authentication user or payment was created during those checks. Authenticated property registration, real Stripe Checkout and signed webhook activation remain outstanding. See [staging preparation and validation](staging-billing-preparation-2026-12-12.md).

## Published navigation release — 12 December 2026

The website commit `61dc031cd0127e5f7de4efa2b2bec7c0397d8ea4` and portal HTML commit `d12bee7783b010877ac8fd8a6ec7adc49db98a4e` are published. That navigation release passed 135 automated tests, and the live public £94/month example carried its selections into customer sign-in. The subsequent backend hardening is published at `cf34f261a701c4ce359146f7c8ff7347bc982267`; both production billing functions are now **ACTIVE version 4** and the portal/backend suite passed **153 tests**. This verifies the public handoff and software boundaries, not a completed customer payment. See the [release record](release-2026-12-12.md).
