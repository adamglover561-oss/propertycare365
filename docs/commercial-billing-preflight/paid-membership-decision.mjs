// Commercial billing lifecycle prototype. No network calls, no persistence, no charging.
// Inputs must be normalized from a server-verified Stripe webhook plus freshly retrieved
// invoice/subscription objects, NOT customer input. Persist event receipt and membership
// update in the same database transaction; the caller must enforce uniqueness.
const expectedAccount = 'acct_1UMnEtDiULGT2IoB';
function paidMembershipDecision(input) {
 const {event, invoice, subscription, approvedQuote, now} = input || {};
 if (!event || event.signatureVerified !== true || event.accountId !== expectedAccount ||
     event.livemode !== true || !event.id) return {action:'reject',reason:'untrusted_event'};
 if (event.type !== 'invoice.paid') return {action:'ignore',reason:'not_paid_invoice'};
 if (!invoice || !subscription || !approvedQuote || !Number.isSafeInteger(now)) return {action:'reject',reason:'missing_context'};
 if (invoice.livemode !== true || subscription.livemode !== true ||
     invoice.id !== event.invoiceId || invoice.subscriptionId !== subscription.id ||
     invoice.customerId !== subscription.customerId ||
     subscription.id !== approvedQuote.stripeSubscriptionId ||
     subscription.customerId !== approvedQuote.stripeCustomerId ||
     subscription.app !== 'pc360-commercial' || subscription.quoteId !== approvedQuote.id ||
     subscription.orgId !== approvedQuote.orgId || subscription.version !== approvedQuote.version ||
     !['approved','active'].includes(approvedQuote.state)) return {action:'reject',reason:'membership_mismatch'};
 if (invoice.status !== 'paid' || !Number.isSafeInteger(invoice.amountPaid) ||
     !Number.isSafeInteger(invoice.amountDue) || !Number.isSafeInteger(approvedQuote.monthlyGrossPence) ||
     approvedQuote.monthlyGrossPence <= 0 || invoice.currency !== 'gbp' ||
     invoice.amountDue !== approvedQuote.monthlyGrossPence || invoice.amountPaid !== invoice.amountDue ||
     invoice.paidOutOfBand !== false) return {action:'reject',reason:'payment_mismatch'};
 if (subscription.status !== 'active' || !Number.isSafeInteger(invoice.periodEnd) ||
     invoice.periodEnd <= now) return {action:'ignore',reason:'not_currently_entitled'};
 if (!Number.isSafeInteger(approvedQuote.paidThrough) || approvedQuote.paidThrough < 0) return {action:'reject',reason:'invalid_current_state'};
 if (invoice.periodEnd <= approvedQuote.paidThrough) return {action:'ignore',reason:'already_covered_period'};
 return {action:'record_paid',eventId:event.id,invoiceId:invoice.id,subscriptionId:subscription.id,
   orgId:approvedQuote.orgId,quoteId:approvedQuote.id,paidThrough:invoice.periodEnd,amountPence:invoice.amountPaid};
}
export {paidMembershipDecision};
