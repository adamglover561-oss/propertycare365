# Cornwall pilot release and acceptance record

12 December 2026. Customer-facing corrections approved for the Cornwall pilot. Paid sign-up remains closed. The Domestic site and billing settings are outside this release.

## Customer experience

- [Commercial website](https://propertycare360-commercial-website.onrender.com/) at `87bc5c9bb082bf8ce77a5792d242fa833f516d1b`. [Portal](https://propertycare360-commercial.onrender.com/?customer=1) at `313aaa37339d136cec2e7e159216e540c8f588c4`. Render reported both releases live.
- [Staging calculator](https://propertycare360-business-testing.onrender.com/business-preview/commercial/pricing.html?plan=professional) and [draft terms in the checkout sandbox](https://propertycare360-business-testing.onrender.com/business-preview/billing/terms.html). Use invented data only.
- A complete first register of 2–100 same-type locations can be saved together against a saved estimate. Paste location name and optional postcode in estimate order. Review per-row appliance counts and type and confirm. Use individual entry for existing registers or a mix of property types. A price estimate alone creates no paid entitlement.
- Grouped service prices require individual review. A standard 45 LPG boiler estimate with 20 visits is £445 per month. No automatic £415 offer. Draft Commercial terms replace the earlier proposed discount schedule for testing. New checkout requests for grouped service or a servicing choice with no appliances are blocked on the server.
- Proposed membership starts with 12 monthly payments, then 30 days’ notice. Each visit includes attendance and up to 30 minutes of diagnosis. Unused visits reset annually. Standard unvented cylinders are £90 per annual service. Price changes and extras need agreement first. Settlement on early exit is limited to unfunded benefits used, capped at remaining initial instalments.

## Evidence

140 selected tests passed. Chromium checks with simulated sign-in services covered 320, 375, 390, 430, 768 and 1280 pixel layouts. Physical iPhone and Safari testing remains open. The two rollback tests belong only on isolated staging. The first verified a 50-property £419.84 portfolio, manager permissions, changed selections, duplicate rows, transaction rollback and a repeat attempt. The second verified the £94 estimate, one fault and queued alert after a retry, quote approval, assignment, engineer completion and a certificate database reference. No external email or PDF delivery was tested by those transactions.

## Before accepting live payment

1. Sign in to the isolated staging customer account using the normal verification flow. Avoid changing any real portfolio. Validate the dedicated sandbox configuration, hosted payment, signed paid event, repeated event, cancellation, payment failure, retry and billing portal. Check that entitlement changes once and only for the correct business. Keep live payment switches off until verified.
2. Validate a real test alert to an approved inbox, acknowledgement and backup contact. Confirm engineer access and retrieval of a fictional PDF through the actual signed-in UI. Test a physical iPhone. A queued alert or a certificate record alone cannot prove delivery.
3. Finalise written hours and service scope, refunds, cancellation, payment recovery, amendments and allowance accounting. Check [draft privacy notice](commercial-privacy-review-2026-12-12.md). Publish agreed terms and privacy pages with stable URLs before a paid release.
4. Time five independent first-time testers. Aim for at least four to get the correct price within two minutes, a report in under one minute and a 50-property register in under ten. Record wrong locations, unapproved extras and jobs where a customer had to chase. Keep the pilot supervised until those cases are understood.
