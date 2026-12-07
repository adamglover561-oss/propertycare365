# Property Care 360 marketing attribution — development review only

Branch: feature/pc360-marketing-attribution. No merge, deployment, SQL execution or ad spend authorized.

## Links
- https://propertycare360.co.uk/?ref=tiktok
- https://propertycare360.co.uk/?ref=youtube
- https://propertycare360.co.uk/?ref=google_ads
- https://propertycare360.co.uk/?ref=qr_print
- Direct example: https://propertycare360.co.uk/app/?signup=1&ref=youtube

## Decisions and limits
Referral capture now follows explicit tagged links to all same-origin app links, preserves signup=1 and avoids writing marketing browser storage without consent. No cross-visit or app-install attribution; an untagged return is unknown. First source becomes immutable once the customer row is created; auth metadata before that is self-reported, not trusted identity. Existing historical tags may be backfilled from mutable metadata and are not proof of acquisition. Full landing URLs, click IDs and other ad trackers are not persisted; defer consent design and Google Ads conversion import. Existing checkout reference and Stripe webhook are unchanged.
Report counts distinct registered customer rows and customers with positive paid subscription invoice records, plus gross active recurring plan value for paid properties. Refund reconciliation, historical cohort filters, spend/CAC, clicks and Google Ads import are not implemented; do not infer net revenue or causation. Report includes archived history and excludes only the two known internal/demo addresses already in existing admin code. Review other test accounts before using figures.
SQL is a review draft, NOT in migrations, because no Supabase CLI/local database was available to generate and validate a migration. On staging, generate a migration via CLI, test triggers and admin/non-admin RLS, verify historical tags and refund behavior. Run database advisors before production approval. If old draft SQL is reapplied after the trigger exists, it will not overwrite existing attributions.
## Test plan
1. Run node --test tests/marketing-attribution.test.cjs and existing membership tests.
2. Create a separate domestic staging project with test Stripe keys and payment links; do not use commercial staging or production credentials.
3. Verify each link on mobile/Safari, direct signup, email verification, reload, two tabs, untagged signup and shared tablet. Confirm no marketing storage and source stays immutable.
4. Create test registrations and verify admin report; non-admin cannot see aggregate or change saved source. Ensure no user can attribute another customer.
5. Use Stripe test mode: successful payment, decline, duplicate webhook, invoice-before-checkout, second property, cancellation and refund. Compare DB customer IDs, invoices and active MRR; deduplicate payments. Verify no live notifications or actual charges.
6. Obtain explicit approval before merging main (Render auto-deploys) or executing production migration; deploy schema first, then frontend. Rollback UI via revert only; retain historical attribution data pending review.
