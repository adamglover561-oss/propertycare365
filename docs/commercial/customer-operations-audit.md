# Commercial customer operations audit

Review date: 11 December 2026. Scope: customer and engineer operations outside the billing implementation, after the estimate/authentication review.

## Result and evidence limits

No additional release blocker was found in the reviewed customer operations. The review identified and prepared a safe property-details editor and read-only engineer photo access. Those changes were integrated into the portal by the release owner, together with the certificate-download scope check and billing-status refresh after an appliance is added.

Evidence consists of source review, read-only production schema/function/policy metadata, static selector checks, and 22 focused mock-based property/photo tests. **Property editing was not tested through a signed-in browser or a live database write.** Authenticated customer, staff and engineer journeys still require normal acceptance testing with authorised accounts. The release owner's public, signed-out browser checks are a separate verification activity.

This audit created no live property, appliance, fault, test job, invitation, certificate upload or email. It made no database or storage permission changes.

## Reviewed flows

| Flow | Source and database evidence | Outcome |
|---|---|---|
| Add a property with several appliances | The form supplies four appliance quantities to `pc360_add_property_with_appliances`. The server checks manager membership and accepts 0–20 of each appliance kind. Property and appliance rows are created within the same database function. | Supports multiple appliances during property creation. The form shows an unconfirmed-save message when the result is uncertain. |
| Add make, model and serial number later | All three database columns are nullable. The appliance editor submits optional blank values as null, with field length limits. Manager-only update policies and column grants prevent changing appliance IDs, organisation, property binding or kind through these detail edits. | Missing manufacturer details do not prevent recording the appliances. These details can be completed later. |
| Edit property details | Existing grants allow the descriptive fields and postcode, with manager/organisation RLS. The new helper edits only name/address label and postcode and filters the update by organisation, property ID and previously loaded values. | Zero-row/conflicting updates are not called successful. Stale user, organisation and view contexts are rejected. No delete or quantity change is included. |
| Report a fault | The browser preserves a request reference across uncertain submissions and coordinates matching submissions across tabs. `pc360_ss_report_fault_once` validates details, authorises the manager or accepted property invitee, and only reuses an existing request when actor, organisation, property and payload match. | Safe retry behavior is present in source and server logic. No live fault was submitted in this audit. |
| View existing requests and status | Customer queries filter the current organisation. Database read policies restrict customers to their organisations and engineers to assigned jobs. Customer cards show appointments, completion outcomes and follow-up text. | Existing source scope checks and database policies support the intended separation. The request view is limited to the latest 200 records. |
| Invite team members to a property | The server checks manager access to the selected property, normalises the email and reuses an active matching invitation. Acceptance requires the invited verified email, a valid invitation and no revocation. | Invitations are property-specific and cannot be accepted simply by possessing the link with another email. No invitation was created or sent during this audit. |
| Upload, list and download certificates | The certificate bucket is private and restricted to PDFs up to 10 MB. The UI checks the PDF header. Metadata rows are bound to an inspection in the same organisation through a composite foreign key. Storage access is bound to the recorded file path and organisation membership. | Uploads can be retried against an existing metadata record after an uncertain file outcome. The release integration added a user/org/view check after download, before triggering the file download. |
| Engineer actions | Assignment policies restrict visible assignments and jobs. The database guard allows an assignee to advance Planned → In progress → Completed, not reschedule or reopen work. Completion evidence and follow-up requirements are checked by database triggers. | UI actions align with the server transition restrictions. Structured completion remains immutable once recorded. |
| Engineer photograph access | Existing photo read access follows the visible job. Before/after uploads are restricted to operators by the existing Storage policy. The integrated engineer panel explicitly uses read-only mode. | Engineers can view existing assigned-job photographs. No additional upload permission was granted. |

All literal DOM ID selectors and directly referenced static form field names resolved during the source check. Dynamic forms use visible labels and action text for the reviewed property, appliance, completion and certificate controls. This was not a complete screen-reader or keyboard-navigation audit.

## Property editor verification

The isolated helper was integrated from `portal-property-edit.js` into `public/commercial-production-admin/index.html`. Tests in `tests/commercial/property-edit.test.mjs` exercise the integrated production helper once it is present.

The 22 passing cases cover:

- Only the name and postcode are sent, with trimming, postcode uppercasing and blank-to-null handling.
- Organisation/property filters and comparisons against previously loaded values prevent an unnoticed overwrite of a concurrent edit.
- Unchanged or invalid input does not write.
- Non-managers, busy actions, disconnected controls and changed user/org/view contexts cannot submit.
- Zero-row and denied updates retain an unconfirmed outcome.
- A stale response cannot refresh a different account context.
- A successful save followed by a failed refresh is still described as saved, with an instruction to refresh rather than resubmit.
- Cancel restores the previous values without a database action.
- Read-only engineer photos retain available image-view actions and never produce upload forms, including for accounts that also have a manager/operator role.
- Existing customer and operator photo controls remain available outside read-only mode.

Run from the release directory:

```sh
node --test tests/commercial/property-edit.test.mjs
```

The helper and combined candidate script also passed JavaScript syntax checks. The release owner subsequently reported that the integrated combined test suite and script syntax passed.

## Relationship to membership quantities

Manufacturer, model, serial number and customer-reported service dates are descriptive appliance details. Editing them does not change appliance IDs or kinds, so it does not invalidate the quantity snapshot used for checkout.

Adding an appliance does change the portfolio quantities. The release integration now refreshes billing status after a confirmed appliance addition, and checkout eligibility is checked again by the backend. The descriptive property editor does not change appliance quantities, property count or a subscription. Membership amendments and changes to covered sites remain subject to the membership flow and its terms.

There is no separate structured address column in the reviewed property schema. “Property name or address” is the existing descriptive name field; the editor also exposes the existing postcode field.

## Notification status update

The earlier read-only notification snapshot, documented in `notification-audit.md`, found sending disabled and an empty outbox. **Notification sending was enabled later by the release owner.** A subsequent read-only check of `pc360_notify.settings` confirmed `enabled=true`.

The earlier disabled snapshot remains historical evidence, not the current notification status. No emails or test jobs were created by this audit. Notification coverage remains new-fault alerts to the configured administrator and property invitations to the invited email. Provider acceptance, inbox receipt and failure reconciliation are distinct from a saved request or a successful cron schedule.

## Remaining limits

- No destructive property/appliance removal workflow or appliance-kind amendment was introduced. Those actions need a deliberate membership/data-history workflow rather than a generic delete button.
- Engineer before/after photograph uploads remain operator-only under current Storage permissions; the new engineer panel is read-only.
- Certificate browsing shows the latest 100 records. Request browsing shows the latest 200 requests. The UI identifies these limits; extended history paging is not part of this release.
- The existing fault-submission path requires browser storage and the Web Locks API. If unavailable, it explains that the request was not sent and directs the customer to the maintenance contact; that fallback was reviewed in source rather than exercised on a device lacking the API.
- This review did not submit live records, exercise actual uploads/downloads in an authenticated browser, assess every mobile viewport or perform a full assistive-technology audit. No claim of comprehensive end-to-end acceptance testing is made.

## Main implementation references

- `public/commercial-production-admin/index.html`: property/appliance forms, fault coordinator, staff invitations, certificate handlers, engineer diary, photo panel and property-details helper.
- `tests/commercial/property-edit.test.mjs`: 22 focused property-edit and read-only photo tests.
- `tests/commercial/portal.test.mjs`: separate estimate-navigation, session and related portal regression checks.
- Production metadata inspected: `pc360_add_property_with_appliances`, `pc360_self_service.report_fault_once`, `make_invite`, `accept_invite`, property/appliance/certificate policies and column grants, Storage bucket policies, and engineer status/completion guards.
