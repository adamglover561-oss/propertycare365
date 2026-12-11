# Commercial deployment verification

11 December 2026, Europe/London.

The portal Render deployment `dep-dce83ot9fdbs73e5uhg0` reported **live**, finished at `2026-12-11T23:06:18.982986Z`, serving application commit `0ea0d7410759c7d598f058f6084b61693ca4c108`. Website deployment `dep-dce7r0c9v7es73a3qhj0` serves commit `f62137601019ab9d7930caaa8ca95ffed2d266f2`. Both services have automatic deployment disabled. This verification update changes documentation only.

## Live responses

All three responses were HTTP 200 and matched their local release files byte for byte.

| Surface | Bytes | SHA-256 |
| --- | ---: | --- |
| [portal](https://propertycare360-commercial.onrender.com/?customer=1) | 135932 | `7cd2c3b39e9bf672f5ea0c28afab988e530b85261a51713fabfb9d81c3f06f3b` |
| [pricing](https://propertycare360-commercial-website.onrender.com/pricing.html) | 34010 | `893302d29b7ed070cba28a11c28191e7338421e1f12e1bdd14b5efed281dfd86` |
| [homepage](https://propertycare360-commercial-website.onrender.com/) | 10074 | `33b6b4558ebb4c95bb96f5684b51e8b35b48086fd010d8ed1f09983e75bfdd10` |

## Browser acceptance checks

- Four properties: gas at property 1, oil at property 2, one cylinder each at properties 3 and 4, ten shared call-outs, annual servicing selected, no grouped discount. The live calculator showed £109.84/month, £1,318.08 across twelve rounded monthly payments and no added VAT.
- The primary Continue button appeared in the estimate card before the FAQs.
- Continue preserved that selection in the portal and initialization reached Ready to sign in.
- After deploying the portal update, refresh retained the estimate and Change estimate restored the same quantities and price on the calculator.
- Loading the example, refreshing and selecting Undo restored the prior £109.84 selection.
- The review tab was left on the live pricing page with the recovered estimate.

## Backend and payment boundaries

The Commercial billing API and webhook are ACTIVE at version 2. Their deployed code corresponds to the application commit above. The database migration is `20261211225410_commercial_billing_checkout_and_verified_status`.

The API's unauthenticated request returned 401, allowed-origin preflight succeeded, foreign-origin preflight returned 403, and the unconfigured webhook returned 503 without mutation. The live Commercial Stripe account currently has no registered webhook endpoints. Creating one remains sequenced after secure server-key setup so an unconfigured handler does not accumulate delivery failures.

The payment switches remain false. No live charge or subscription was created. The missing server key, signing secret, approved Commercial terms and real sandbox acceptance remain release blockers, as described in [the full audit](release-audit-2026-12-11.md) and [launch decisions](launch-decisions.md).

This record does not claim a signed-in customer browser test, a physical iPhone test, actual email inbox delivery or live payment settlement.
