# Isolated staging billing prerequisites — 12 December 2026

**Status: schema applied, rollback regression passed and non-secret test configuration saved; payment credentials and a real Stripe test remain pending.** The exact reviewed SQL was applied to existing Supabase project `enswcgozxupywqxpvits` as **`20261212091426_commercial_staging_billing_prerequisites`**. Both staging billing functions are deployed at version 1 with the reviewed production version 4 source. The test bootstrap option is saved as true, but checkout enablement and sandbox verification remain false. No Stripe keys/signing secrets are configured; this preparation does not activate collection or establish verification.

## Target and boundaries

| Purpose | Exact target |
| --- | --- |
| Staging database to prepare | `enswcgozxupywqxpvits` |
| Production used for schema comparison only | `banoyvyvkbnpbkwktoyo` |
| Staging browser origin | `https://propertycare360-business-testing.onrender.com` |
| Published isolated checkout page | `/business-preview/billing/` |
| Published sandbox terms page | `/business-preview/billing/terms.html` |
| Local candidate | `docs/commercial/staging-billing-prerequisites-2026-12-12.sql` |

The Render service publishes `business-dist`; its build copies the source into `business-dist/business-preview/`. Source `public/business-preview/billing/index.html` is served under **/business-preview/billing/**. The shorter /billing/ path is not the verified mapping.

Review used schema and migration metadata only. The subsequent database regression created synthetic `example.invalid` identities and portfolios inside a transaction that ended in ROLLBACK; no customer rows were copied or used as fixtures. Existing production migration files, staging fixtures and onboarding were preserved. No invitation, fault, job, reminder or notification workflow was invoked.

## Reviewed gaps and installed prerequisites

Before preparation, staging ended at `20261210213007_commercial_portfolio_draft_plans`. It already had the business org/member/property tables and legacy draft-pricing workflows. Migration `20261212091426` now supplies the following previously missing capabilities:

| Required capability | New tables | New RPCs |
| --- | --- | --- |
| Individual appliances | `pc360_business_appliances` | `pc360_add_property_with_appliances` |
| Saved selections | `pc360_business_estimate_drafts` | `pc360_save_estimate_draft` |
| Authoritative price and portfolio comparison | None | `pc360_check_membership_estimate` |
| Stripe checkout and verified status | `pc360_business_billing_accounts`, `pc360_business_checkout_attempts`, `pc360_business_billing_events`, `pc360_business_billing_portal_operations` | Five `pc360_billing_*` functions from the existing billing migration |

The org/member/property constraints, org/member/property/operator RLS policies and their table grants match production. In particular, properties already have the composite `UNIQUE (org_id, id)` needed for the appliance foreign key. All four base tables have RLS enabled. Metadata inspection found no user triggers on the org, member or property tables.

Staging already has working verified-email onboarding through `pc360_ss_create_owner(text)` → `pc360_self_service.create_owner(text)`. It checks the signed-in user's confirmed email, uses an advisory lock, and returns the existing owner organization on repeat calls. **Do not replay production migration 20261211211605.** That migration depends on production launch/enrolment controls and includes historical identity-specific verification material. A later isolated staging frontend must use staging's existing onboarding contract rather than call absent `pc360_prod_*` gate functions.

## Reproducible source and candidate

The first three blocks were recovered directly from production's `supabase_migrations.schema_migrations.statements`. Production has no later migration beyond the billing migration listed below. The local billing migration matches its recorded production SQL after trimming trailing whitespace.

| Source version | Source name | SHA-256 of copied block |
| --- | --- | --- |
| 20261211214039 | commercial_property_individual_appliance_register | `001f9a24702765931d4ce468963500d230b222882c91f3dc84a21811fe189bd2` |
| 20261211215404 | commercial_saved_membership_estimate_drafts | `7b2753b5bead89cc97301365c79140437276fb177eb95f2325ed63cfeca2ee11` |
| 20261211220428 | commercial_server_side_membership_price_preflight | `c1f00af1c0b2e3b761014067213f404a3f9c2138c450d619680e8bc00b0bb751` |
| 20261211225410 | commercial_billing_checkout_and_verified_status | `d10854c9366ca295c3bf2b9b0706ffaf68b19e5992a7c9b686fa6dba0ec804ba` |

The billing block is copied from `supabase/commercial-migrations/20261211225410_commercial_billing_checkout_and_verified_status.sql`, with only its outer transaction and introductory comments omitted so the combined candidate has one transaction. The three earlier blocks are unchanged. Source markers in the candidate delimit every block. The full billing source file SHA-256 is `15d986b914616958f2d130b5220a380edcc1bbae46f6cff7cc7200f07d2dcb0e`.

The candidate adds **six tables, six explicit indexes, seven policies and eight functions**. Primary-key and unique constraints add nine further backing indexes, giving fifteen indexes on the six new tables. It also includes:

- Preconditions requiring the existing staging migration marker and verified-email onboarding, RLS on the base tables, and the composite property key.
- Rejection of production namespaces/markers and any existing target table or RPC, preventing accidental replacement or replay.
- One transaction with a five-second lock timeout and sixty-second statement timeout.
- Explicit service-role grants on the new appliance and draft objects, matching production's effective privileges without relying on global defaults.
- Metadata-only postconditions checking RLS, absence of anonymous access, limited customer billing status access, and server-only execution of the five billing mutation RPCs.

It contains no top-level inserts, updates, deletes, fixture calls, external network calls, new triggers, cron changes, extensions or new database schemas. The INSERT/UPDATE statements inside function definitions run only when those functions are called later. It preserves the production calculator, zero-VAT treatment, matching-portfolio checks and existing specialist/discount eligibility restrictions.

Candidate SHA-256: `19ff9007265643c81c7696aeebbb31e8f78697a6f959a7c93253b797f99605a9`.

## Checks completed and remaining limits

Completed before application:

- PostgreSQL syntax parser `pglast 8.9` accepted all **59 top-level statements**.
- Its PL/pgSQL parser accepted all **eight functions and two guard blocks**.
- All four source blocks were compared exactly against the recovered/original definitions.
- Parsed statement inspection found no top-level data or workflow mutations.
- Read-only checks against staging returned true for every precondition: marker, base RLS, composite property key, existing onboarding, absent production markers and absent target tables/functions.
- Independent metadata comparison found identical base columns, constraints, policies, grants and RLS flags in staging and production. All four recorded migration hashes and all eight current production RPC body hashes matched the copied sources; every new RPC is security invoker with an empty search path.

The reviewed candidate was then applied through the provider explicitly targeting **`enswcgozxupywqxpvits`**, and the provider returned success. Its persisted migration name/version is recorded above. The SQL file is preserved byte-for-byte, including its original pre-application review comments, so its SHA-256 remains the reviewed artifact's identity. **Do not reapply it**: its guards intentionally reject an already-prepared database. SQL cannot itself authenticate a Supabase project reference.

The existing staging onboarding definitions retained these exact `md5(pg_get_functiondef(oid))` values after application:

| Function | Definition MD5 |
| --- | --- |
| `pc360_self_service.create_owner(text)` | `966483b9cb96f796ab6201bffbee94e0` |
| `pc360_self_service.verified_email()` | `52dd45f7cd03dda7a2a6a8c2051357a1` |
| `public.pc360_ss_create_owner(text)` | `9ac539121f96172db7f806661fe93d41` |

## Persisted permissions and rollback regression

Post-application metadata confirmed:

- All six new tables have RLS enabled and no anonymous table or column access.
- Authenticated customers have the intended appliance/estimate privileges subject to RLS. They have no writes to the four billing tables and only the permitted manager-scoped billing status columns.
- All eight new function bodies match the production sources. The three customer RPCs permit authenticated execution; the five billing mutation RPCs are service-role-only. All eight remain security invoker with an empty search path.
- No user triggers exist on `auth.users`, owner-account, organisation, member, property or new billing/estimate/appliance tables. Existing invitation/job/draft triggers were not invoked by the regression.
- The five pre-existing Edge Functions retain their exact source hashes, versions, status and JWT configuration. They are the email probe, fault test, invitation test, notification worker and staging alert dispatcher.

The existing unmodified `docs/commercial/tests/billing-database-regression.sql` was reviewed before execution and run only against staging. Its SHA-256 is `7fc760f7831dcf216015d967afe9c0ce0d921d446c61a742c484f1d8ab4644b7`. The parsed script has one BEGIN and one ROLLBACK, uses only synthetic identities/portfolios and local roles, and has no external network, email, invitation or job calls. The verified staging onboarding functions it calls likewise have no external effects.

The database returned **PASS** for billing grants/RLS; manager, viewer, foreign-organisation and anonymous isolation; £94/no VAT; immutable replay; duplicate claim prevention; amount/count/portfolio rejection; expiry and replacement attempts; event application before session save; event deduplication/CAS; stale-attempt isolation; cancellation state; customer-bound portal access; and static property/appliance snapshot locks.

An independent query after ROLLBACK confirmed the before/after counts were identical: **zero synthetic audit users, zero synthetic audit organisations, and zero rows in all six newly created tables**. The regression did not exercise two simultaneous database connections; concurrency lock structure was checked statically.

### Operational metadata and known issues

Cron metadata captured before and after the regression is unchanged: `pc360-commercial-mock-fault-alerts` remains inactive and `pc360-commercial-notification-worker` remains active, each with the existing every-minute schedule. No pre-migration cron snapshot was captured, so this is a regression before/after comparison, not an independently measured migration before/after comparison. The reviewed migration contains no schedule, worker or trigger alterations.

Supabase security, performance and health issue checks all completed. The warning set matches the recorded baseline and was unchanged after the regression:

| Existing warning | Affected items | Reference |
| --- | --- | --- |
| Leaked-password protection disabled | Auth configuration | [Supabase password protection](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection) |
| Extension in `public` | Existing `pg_net` extension | [Extension schema guidance](https://supabase.com/docs/guides/database/database-linter?lint=0014_extension_in_public) |
| Multiple permissive policies | Four findings across existing jobs SELECT/UPDATE, organisations SELECT and properties SELECT | [Policy performance guidance](https://supabase.com/docs/guides/database/database-linter?lint=0006_multiple_permissive_policies) |

No new warning or critical issue was reported for the added billing objects. These baseline items were not changed as part of the payment preparation.

## Staging backend and Stripe test-mode state

`pc360-commercial-billing` is ACTIVE version 1 with gateway JWT verification enabled. `pc360-commercial-stripe-webhook` is ACTIVE version 1 with gateway JWT verification disabled and application signature validation retained. Exact three-file readback matched commit `cf34f261a701c4ce359146f7c8ff7347bc982267` and the production version 4 bundles. Billing bundle digest: `974247ee32426c5ac5c8129388ee030d953699ef880963e6a4fb6fbb0da0bcf6`; webhook bundle digest: `ec99d0029620d84d37ae223905adbc47c74a641f01bb60f92cc92bb5b21105b7`.

The selected Stripe account `acct_1UMnEtDiULGT2IoB` has a separate test-mode product **`prod_VnN9h6oMYYGxo4`**, **Property Care 360 Commercial - Sandbox Test**, with `app=pc360_commercial`. Its £94 GBP/month default fixture price is `price_1UlmPNDiULGT2IoBAB0cjfpr`. Runtime must still calculate its inline price from the saved portfolio. This is test mode within the same selected account, using separate objects and keys; it must not use the live product or the historical account.

No test Checkout Session, subscription, payment, restricted key or registered webhook has been created. No Commercial test-mode portal profile has been created or installed. An existing secure management route saved the following non-secret staging configuration; the write returned success and the configuration names/presence were verified:

| Setting | Saved state |
| --- | --- |
| `PC360_BILLING_ENABLED` | `false` |
| `PC360_BILLING_SANDBOX_VERIFIED` | `false` |
| `PC360_BILLING_SANDBOX_BOOTSTRAP` | `true` |
| `PC360_BILLING_TAX_MODE` | `none` |
| `PC360_STRIPE_ACCOUNT_ID` | `acct_1UMnEtDiULGT2IoB` |
| `PC360_STRIPE_LIVEMODE` | `false` |
| `PC360_STRIPE_PRODUCT_ID` | `prod_VnN9h6oMYYGxo4` |
| `PC360_MEMBERSHIP_TERMS_VERSION` | `pc360-commercial-sandbox-test-2026-12-12` |
| `PC360_MEMBERSHIP_TERMS_URL` | `https://propertycare360-business-testing.onrender.com/business-preview/billing/terms.html` |

`PC360_STRIPE_SECRET_KEY` and `PC360_STRIPE_WEBHOOK_SECRET` are absent, and the Commercial test portal configuration is pending. Bootstrap true does not bypass those requirements or the disabled-checkout switch. No management credentials were newly created, and no actual Stripe test result is claimed.

Production separately has a dedicated non-default live portal profile installed. Following explicit owner approval, its first-created shared account default was neutralised and verified with all features/login off and headline/return URL null; it remains active/live/default. The dedicated profile is unchanged. See [billing setup](billing-setup.md). Neither live profile belongs in this staging configuration.

## Published staging frontend

Testing branch **`feature/pc360-business-portal`** now points to **`b3655a14ce1153ac1d01d74d8830cd2080b7b075`**, parent `6f1191c3f59b41bb020c4a9329b0b292e0d325c2`, containing three isolated sandbox frontend files. Render service `srv-dc6sidrrjlhs7381n3t0`, deployment **`dep-dceh60k9v7es73b2kvhg`**, started at 09:25:22 UTC and completed LIVE at **09:25:40.395562 UTC on 12 December 2026**, with the exact expected commit.

The [testing portal](https://propertycare360-business-testing.onrender.com/business-preview/billing/) returned HTTP 200 and exactly matched SHA-256 `e98e5e2b70e371b9e3b4b237e254201d4eb39feef288b6c742bcc60750908cf6`. [Test-only terms](https://propertycare360-business-testing.onrender.com/business-preview/billing/terms.html) returned HTTP 200 and exactly matched `28e2c059bbbba87d4839787423faf007513fdfd7d42f4b77a0bc68479b138abd`.

An actual browser check confirmed the visible test notice and default **one property, six gas boilers, five calls, annual servicing, £94/month**. **Keep test estimate** displayed the correct signed-out summary and login. Reload retained every selected quantity and the £94 amount, leaving the page ready for staging sign-in. No authentication user was created and no payment was started. This establishes public rendering and draft persistence only; it does not verify authenticated property registration, Stripe payment or webhook activation, and it does not approve Commercial customer terms.

## Remaining application and verification plan

Schema application, rollback regression and public staging frontend checks are complete. The following workflow steps remain:

1. Verify authenticated staging sign-in, existing owner onboarding, property/appliance registration and the explicit price/terms/purchase review with separately controlled synthetic identities. Preserve its staging-only connection and omit operational invitation, fault and notification flows.
2. Complete the test-mode restricted key, Commercial portal configuration and registered Stripe webhook/signing secret through secure provider configuration, retaining the verified test terms URL. Deployed source and saved non-secret settings alone must not advertise payment availability.
3. Preserve the project-bound bootstrap and test-only mode/account/product settings. Enable test checkout only after the missing credentials and portal configuration are valid; keep the verification flag false while running the first genuine test.
4. Use separately controlled synthetic test identities to complete the authenticated property/appliance-to-checkout journey, exercise cancelled/failed/successful payment and retries, and verify the signed webhook activates only the paid test organisation. A successful redirect is not payment proof.
5. Record the real Stripe test objects, signed event/delivery evidence and resulting membership state before setting sandbox verification. Production remains disabled until secure live setup and the [owner's membership decisions](membership-owner-decisions-2026-12-12.md) are complete.

Keep checkout disabled while the remaining configuration is incomplete and leave the applied additive schema in place. Do not reset staging, replay this migration or drop tables that may acquire test records.

### Primary documentation

[Supabase Data API security](https://supabase.com/docs/guides/api/securing-your-api) explains the separate roles of grants and RLS and the need for explicit privileges. [Supabase changelog](https://supabase.com/changelog) was checked during preparation. No platform-default or existing-workflow changes are part of this candidate.

## Staging Auth billing redirects — verified 12 December 2026

The existing authorized configuration connection confirmed staging Auth was `ACTIVE_HEALTHY` before this change. An immediate pre-write read found `uri_allow_list` empty and `site_url` equal to `http://localhost:3000`. One successful management update submitted only `uri_allow_list`, adding these two exact trusted redirect URLs:

- `https://propertycare360-business-testing.onrender.com/business-preview/billing/?customer=1&checkout=1`
- `https://propertycare360-business-testing.onrender.com/business-preview/billing/?customer=1&reset=1`

Fresh readback confirmed the saved allowlist is exactly this two-URL set and `site_url` remains `http://localhost:3000`. No Site URL, SMTP, authentication policy or other configuration field was submitted. The successful management update targeted only `enswcgozxupywqxpvits`.

This verifies the redirect configuration only. No signup, recovery email or user creation was invoked, and actual confirmation/recovery delivery remains untested.

