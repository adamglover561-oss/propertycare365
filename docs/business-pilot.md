# Property Care 360 Business — pilot specification

## Objective
Validate demand among local letting agents and holiday-let operators before enabling paid business subscriptions. Preserve existing homeowner membership, pricing and terms.

## Pilot
- Start with a small portfolio of eligible domestic-type installations in the existing service area; commercial premises and additional appliances require a survey and quotation.
- Discover portfolio size, fuel types, number of appliances, current contractors, existing software and renewal administration burden.
- No payment, automatic coverage, guaranteed attendance time or promise of statutory compliance during discovery.

## Production requirements
1. Authenticated organisation accounts, with property membership and explicitly assigned staff access. Server-side authorisation for every record; test access isolation between organisations and existing domestic customers.
2. Property and appliance register; distinguish service, statutory check and other inspection types. Store the confirmed next due date, evidence source and reviewer; missing dates are unknown, never compliant.
3. Secure certificate storage with restricted download access, upload validation, retention/deletion rules and audit trail. Do not store private customer documents in this public GitHub repository.
4. Reminder job using confirmed dates and Europe/London dates, with configurable lead times, retry/idempotency and a clear record of delivery. No statutory interval should be inferred until the relevant property/appliance rules have been verified.
5. Property-specific maintenance requests integrated with existing owner workflow; acknowledgement is not an appointment confirmation.
6. Quoted plan terms and Stripe subscriptions only after eligibility and cost model are signed off. Separate parts, repairs, additional appliances, specialist work and out-of-hours costs unless explicitly priced into the agreement.

## Commercial validation
Calculate annual engineer hours for planned visits, travel, call-outs, admin and contingency. Use actual fully loaded hourly costs, payment fees, VAT treatment where applicable and target margin. Do not automatically extend domestic call-out allowances or discounts to commercial portfolios. Consider a separate coordination-only offering for operators with established contractors.

## Release gates
- Browser test mobile and desktop; unit tests for due-date boundaries and missing dates.
- Verify existing customer login, membership, payment and call-out flows remain unchanged.
- Test organisation isolation, private document access, reminder delivery and billing in a non-production environment.
- Agree service scope, exclusions, legal obligations, data handling and price with the owner before any production deployment.
- Obtain feedback from prospective pilot customers; proceed with a small approved cohort, measure support effort and profitability before scaling.
