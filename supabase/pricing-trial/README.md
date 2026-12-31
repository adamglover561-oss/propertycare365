# Commercial software pricing trial

Only the existing Commercial testing service and its staging project use this schedule. The Cornwall pilot, Domestic billing, current customer agreements and existing quotations are unchanged.

## Check a price

[Try six boilers at one site](https://propertycare360-business-testing.onrender.com/business-preview/commercial/pricing.html?example=six) or [six sites with one boiler each](https://propertycare360-business-testing.onrender.com/business-preview/commercial/pricing.html?example=multi). Each example uses five shared daytime visits. Anyone with the testing URL can review the figures without signing in. Use invented data.

| Properties | Monthly software fee |
| --- | ---: |
| 1–5 | £14.99 |
| 6–15 | £24.99 |
| 16–25 | £29 |
| 26–50 | £29 plus 80p for each property above 25 |
| 51–100 | £49 plus 60p for each property above 50 |

Price the portfolio once. Count addresses or separately registered units, regardless of the number of appliances. Keep the annual gas and LPG service at £80, oil at £110, standard unvented cylinder at £90 and each shared visit at £60. Review grouped servicing separately. Round the combined monthly total up to a whole penny.

## Measure the commercial effect

A six-boiler property with five visits is £79.99 a month under the trial, or £959.88 over 12 months. At full use, standard charges total £780, leaving £179.88 above the standard work value before overhead. That difference is not profit. The corresponding amount at the current pilot price of £94 is £348.

For the first band, 20 clients at £14.99 yield £299.80 in monthly software fees compared with £290 from 10 clients at £29. In the second band, 12 at £24.99 yield £299.88. Keep software fees separate from the revenue needed to deliver services. Track time spent travelling, on site and administering each portfolio.

Before a permanent change, compare qualified prospects in the same property band and with similar appliance counts. Record the fee seen, whether they completed setup without help, and reasons for declining. Check specifically whether the £10 step at six properties or £4.01 step at 16 deters sign-up. Once paid registration opens, compare paid conversion, retained accounts and contribution per qualified enquiry after actual fulfilment costs. Keep original quotes intact. No customer outreach is part of this software trial.

## Technical checks

- Run `node --test tests/commercial-billing-staging.test.mjs tests/commercial-pricing-trial.test.mjs supabase/functions/tests/commercial-billing.test.mjs` on Node 22 or newer.
- The billing handler uses its validated environment to select the test rate. Browser input cannot select a pricing regime. The two database calculations must agree with the server. The consent screen checks the returned price.
- Apply `fees.sql` only in isolated staging. It checks the starting function versions and stops for existing activity. The database validation in `test.sql` uses disposable fictional fixtures inside a rolled-back transaction. It never contacts Stripe.
- For rollback, first check for newly saved drafts, checkout attempts and subscriptions. Preserve agreed amounts. If there has been no activity, use the saved rollback SQL, restore the previous staging billing implementation and previous static release, then check the original £94 example again. Do not apply the experiment to the production database.
