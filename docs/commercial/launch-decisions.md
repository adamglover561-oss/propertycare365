# Commercial paid-membership launch decisions

Prepared for Adam Glover on 11 December 2026; updated 12 December 2026 with the explicit Stripe account decision and published release. This is an owner decision record, not published customer terms or an accepted contract.

## Stripe account decision — 12 December 2026

Adam explicitly approved: "Use the existing Property Care 360 Stripe account for Commercial too". The selected live account is **`acct_1UMnEtDiULGT2IoB`**, associated with the current `propertycare360.co.uk` business. This supersedes all earlier selection of `acct_1UPHodRZOLvyIAJG` for Commercial.

Commercial needs its own product, billing portal configuration, registered webhook and restricted credentials inside the selected account. These are pending. The former account's product `pc360_commercial_membership` and portal configuration `bpc_1UlccNRZOLvyIAJGEx3xjsX0` are historical and **must not be reused with the selected account**. Existing Domestic services and billing objects remain outside this Commercial setup change. Runtime account configuration is still pending; this decision does not enable payment collection.

## Confirmed for the implementation

- No VAT is added.
- Multiple appliances can belong to one property.
- Make/model/serial details can be supplied later.
- Monthly price depends on the saved property/appliance portfolio, selected annual servicing and the shared call-out allowance.
- Existing reference estimates remain £94/month for one property with six gas boilers and five calls; £109.84/month for the four-property example with gas/oil/two cylinders and ten calls.
- Parts, repairs, extra labour, landlord gas safety checks and out-of-hours work are not silently added to the package.
- Commercial is currently a Cornwall pilot. Unusual sites/appliances and locations outside the supported area require review.

## Decisions needed before customers agree and pay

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

Selected shared live Stripe account: `acct_1UMnEtDiULGT2IoB`. Commercial product ID, customer billing portal configuration ID and registered webhook setup in this account: **pending**. Never copy the historical account's identifiers into this configuration.

The application has no Commercial Stripe server API key configured. Configure it through the secure provider environment, never a public HTML file or chat message. The webhook endpoint has been deployed but is not registered and configured with a matching signing secret. Exact variables and event types are in [billing setup](billing-setup.md).

An actual Stripe sandbox journey remains required. Mocked tests and database regressions are useful evidence but cannot establish that a real customer's payment will settle and activate the correct membership.

The currently configured release switches remain `PC360_BILLING_ENABLED=false` and `PC360_BILLING_SANDBOX_VERIFIED=false`. Do not change these merely to make a payment button appear.

## Published navigation release — 12 December 2026

The website commit `61dc031cd0127e5f7de4efa2b2bec7c0397d8ea4` and portal commit `d12bee7783b010877ac8fd8a6ec7adc49db98a4e` are published, with both Commercial billing functions ACTIVE at version 3. The release passed 135 automated tests. The live public £94/month example carried its property/appliance selections into customer sign-in. This verifies the public handoff, not a completed customer payment. See the [release record](release-2026-12-12.md).
