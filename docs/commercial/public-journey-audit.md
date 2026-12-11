# Property Care 360 Commercial — public journey audit

Audit date: 11 December 2026. Scope: public Commercial homepage, pricing calculator, branding stylesheet, public links and installed-web-app launcher. This is a source and DOM-handler audit; live checkout, account/session recovery and physical-device rendering are handled separately by the main implementation task.

## Outcome

The common Domestic/Commercial colours and permanent Commercial badge are sound. The most valuable improvements are removing friction between estimate, saved account and paid membership, keeping customer selections intact, and showing clear status. Adding more marketing claims before these journeys work would reduce trust.

## Changes deployed from this audit

- `pricing.html`: single primary Continue button within the estimate card, before FAQs, plus copy/print and clear next-step text.
- Strict v1 estimate import; 24-hour session draft restoration; explicit package links override previous drafts; malformed links produce a visible safe fallback.
- Appliance-quantity errors now appear alongside the relevant field and set `aria-invalid`. A deliberate Review highlighted quantities action opens collapsed property details and focuses the first invalid field. Typing does not unexpectedly move focus.
- Invalid bulk quantities are rejected without adding properties.
- Example replacement has Undo. Its previous estimate is preserved through page refresh for 24 hours; repeated example clicks retain the original recovery point.
- Removing a property keeps keyboard focus on an adjacent property instead of losing focus to the document.
- Homepage, visible estimate and copied estimate now state that no VAT is added, following the owner's confirmation. No pricing arithmetic changed.
- Privacy-notice and contact links added to public footers. The general PC360 privacy policy is linked; Domestic membership terms are not represented as Commercial terms.
- Removed the internal margin-approval phrase from customer copy. Conditional discount eligibility remains explicit.

## Remaining priorities

### P0 — Complete the paid-membership journey and its terms

Current public text correctly states that checkout is unavailable. Do not replace that disclosure until the implemented checkout, payment verification and account activation are operational. A successful return from a payment page alone must not imply active membership. Commercial cancellation, call-out scope, extras, eligibility and service scheduling need the actual approved Commercial terms at the point of agreement. This audit does not invent those service promises.

### P1 — Verify the cross-origin return and installed-app journey

The public website and portal use separate origins. The current web-app manifest starts at the marketing homepage, and the portal is reached through an external-origin link. Confirm an iPhone customer can calculate, sign in or verify email, return to the same estimate, and later reopen the installed app without losing the expected session. The launcher service worker correctly does not cache authenticated portal records and gives an explicit offline message.

### P1 — Keep important steps and status obvious

Retest the incoming estimate, saved estimate, payment-pending and active-member states. Each should have one clear next action. A confirmation should contain a durable reference and a clear description of what happened; saving a request must remain distinct from a confirmed engineer appointment.

### P2 — Further accessibility and export polish

- The calculator updates several polite live regions on every change: quick price, full result, property summary and property count. A screen-reader pass should determine whether these produce unnecessary duplicate announcements; prefer one concise price announcement plus targeted errors.
- Print/save PDF currently prints the calculator. A purpose-built estimate summary would make large portfolios easier to share and should retain property/appliance counts, selected call-outs, monthly price, annual total and exclusions.
- Continue mobile rendering checks at 320px, 375px and larger text sizes. Header wrapping and reduced-motion handling are already present; the new error and Undo controls need live visual confirmation.

## Relevant competitor mechanisms

These are observations from official product pages and help documentation, not independent verification of every advertised capability or service level.

| Comparator | Observed mechanism | Practical implication for PC360 |
| --- | --- | --- |
| Fixflo | Its official occupier guide uses branded reporting pages, a category-to-specific-fault sequence, supporting media, property/contact details and a submission confirmation. Its boiler example requires make/model details at that reporting step. | Preserve obvious Commercial identity and property context. Ask for technical details when useful to a repair, while retaining PC360's optional details at membership signup. Give an unmistakable submitted confirmation and reference. |
| Active Housing / Plentific | The official resident platform groups onboarding, repairs, payments and case management into connected self-service journeys, and describes mobile access and case-status integration. | A small set of reliable customer actions and meaningful status is more useful than a feature-heavy dashboard. Keep estimate, account, payment and later service records connected. |
| Help U Property / Dispatch | Its public subscription page separates agent and owner audiences, explains platform fees versus quoted job costs, shows portfolio plans and describes a report-to-invoice sequence. The public trial calls to action lead to its demo/contact section. | Make PC360's inclusions and extras clear before payment. Deliver the direct estimate-to-checkout route the owner wants, and use button labels that describe the next step accurately. Do not copy unverified response-time or dispatch claims. |

### Primary sources

- Fixflo official occupier guide: https://help.fixflo.com/support/solutions/articles/61000256290-how-does-an-occupier-report-an-issue-
- Active Housing / Plentific official resident platform: https://www.activehousing.co.uk/resident-experience-platform/
- Help U Property official subscription website: https://helpuproperty.co.uk/
- Existing PC360 privacy notice: https://propertycare360.co.uk/privacy/

## Validation completed

- JavaScript syntax checked.
- Exact `quote()` function compared with the previous implementation: unchanged.
- Reference prices retained: one gas boiler with no call-outs £35.67/month; six gas boilers plus five shared call-outs £94.00/month; the existing ten-gas-boiler grouped example £117.34/month.
- Actual event handlers exercised in LinkeDOM: input validation, correction, no focus movement while typing, deliberate invalid-field reveal/focus, invalid bulk rejection, valid bulk addition, example replacement, repeated example clicks, Undo, recovery after refresh, keyboard focus after removal, preset precedence, incoming estimate import and outgoing CTA payload.
- Single authoritative Continue button, no duplicate IDs, correct placement before FAQs.
- Public homepage, pricing page, manifest and service worker responded HTTP 200 during the audit. The changes were subsequently deployed in website commit f62137601019ab9d7930caaa8ca95ffed2d266f2. The main task verified the live £109.84 calculation, button placement before FAQs and estimate handoff to the portal.

## Recommended acceptance standard

A standard Cornwall customer should be able to see a clear total without first supplying contact details, add one property with several appliances, continue through one account journey, preserve the selected estimate through verification, review the exact payable amount and terms, pay once, and see an independently verified membership state. Test that journey before making any claim of market superiority.
