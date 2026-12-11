# Commercial paid-membership launch decisions

Prepared for Adam Glover on 11 December 2026. This is an owner decision record, not published customer terms or an accepted contract.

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

Commercial Stripe account: `acct_1UPHodRZOLvyIAJG`. Product: `pc360_commercial_membership`. Customer billing portal configuration: `bpc_1UlccNRZOLvyIAJGEx3xjsX0`.

The application has no Commercial Stripe server API key configured. Configure it through the secure provider environment, never a public HTML file or chat message. The webhook endpoint has been deployed but is not registered and configured with a matching signing secret. Exact variables and event types are in [billing setup](billing-setup.md).

An actual Stripe sandbox journey remains required. Mocked tests and database regressions are useful evidence but cannot establish that a real customer's payment will settle and activate the correct membership.

The currently configured release switches remain `PC360_BILLING_ENABLED=false` and `PC360_BILLING_SANDBOX_VERIFIED=false`. Do not change these merely to make a payment button appear.
