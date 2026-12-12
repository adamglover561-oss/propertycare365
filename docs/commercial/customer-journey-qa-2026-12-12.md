# Commercial pilot checks, 12 December 2026

The release covers the customer, staff, operator and engineer views. It keeps the existing price schedule, the current alert recipient and disabled Commercial payments. The lower software prices and test transactions belong to the separate testing service.

## Operator guidance

1. For a new urgent report, review the property and request reference. Contact the site directly. Check whether a visit has been agreed before recording an appointment. The warning is on screen. There is no second alert recipient.
2. Until an engineer account is set up, arrange attendance directly. The pilot cannot assign a job to an engineer who has no account. Saving an assignment does not send an engineer notification.
3. If a report loses its connection, keep the details intact and retry on the same device. Check request history and the reference before starting a separate report.
4. For a missing PDF, refresh the record list before trying a second attachment. Use the original record if the upload failed. Earlier documents appear under Older certificates.

## Evidence from isolated testing

- The automatic staging worker accepted one fictional report submitted twice and queued one message to the owner. One matching reference appeared in the owner's inbox. The assigned fictional engineer completed an assessment-only record. No customer was contacted.
- A separate database transaction checked quote approval, assignment, visibility before and after assignment, completion and the certificate link. The fictional fixtures were rolled back. The 50-location import exercise checked repeat submissions, invalid data, a changed estimate and permissions.
- In the signed-in test portfolio a test manager uploaded a 687-byte sample through the certificate form. After a reload the private PDF downloaded and matched byte for byte. The shared certificate code also has browser tests covering inspection 260 and certificate 101.
- Stripe test mode rejected the deliberate decline, accepted a retry, and produced one paid £14.99 invoice. The subscription stayed active with a scheduled end date. Operator cancellation then removed access. Both test cancellation steps used the dashboard. Customer billing supported invoices and payment method updates. No live checkout was created.
- 151 automated checks passed across the Commercial portal, calculation, checkout and billing suites including 8,400 combinations. The 50 offline browser cases cover five roles or tasks at five viewport widths in Chromium and WebKit. The account, pricing and registration checks covered six widths. These tests use simulated identities and responses. No physical handset or independent tester was involved.

## Repeating the browser regression checks

Run `python tests/commercial-phone.py` with Python Playwright and the Chromium and WebKit browser binaries installed. For a custom binary, set `CHROMIUM_PATH` or `WEBKIT_PATH`. The script intercepts every request, simulates the first lost response, and requires the retry to use the original reference. The fixtures never call a real database or payment provider.

## Remaining evidence before wider rollout

Use a physical iPhone to verify confirmation from Mail, returning to Safari and PDF retrieval from Files. Observe five first-time users with fictional data. Time the estimate, reporting and a 50-location import separately. Aim for four of five to finish without help within two minutes, one minute and ten minutes respectively. Record any wrong property, duplicate request or unexpected charge. A physical test and these user observations are still outstanding.

The Commercial terms and privacy text remain drafts. Keep paid registration off until the owner agrees the operational and contractual details, including cancellation handling. No automatic pricing or volume discount change was made.
