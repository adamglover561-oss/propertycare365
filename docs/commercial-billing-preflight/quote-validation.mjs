// ISOLATED PROTOTYPE - no Stripe calls, no payments, not deployed.
const rates={"gas":8500,"lpg":8500,"oil":13000,"cylinder":9000};
function quote(rows,callouts,review=false,grouped=false){
 const keys=["gas","lpg","oil","cylinder"];
 if(!Array.isArray(rows)||rows.length<1||rows.length>100||!Number.isInteger(callouts)||callouts<0||callouts>20||typeof review!=="boolean"||typeof grouped!=="boolean")throw Error("Invalid portfolio or call-out allowance");
 let service=0, assets=0;
 for(const row of rows){if(!row||typeof row!=="object")throw Error("Invalid property"); for(const k of keys){const n=row[k];if(!Number.isInteger(n)||n<0||n>20)throw Error("Invalid appliance quantity");service+=n*rates[k];assets+=n;}}
 const platform=2900+Math.max(0,Math.min(rows.length,50)-25)*80+Math.max(0,rows.length-50)*60;
 const discountPercent=grouped&&!review?(assets>=25?10:assets>=10?5:0):0;
 const discount=Math.floor(service*discountPercent/100);
 const netService=service-discount;
 const calls=callouts*7500;
 const annual=platform*12+netService+calls;
 const monthly=Math.ceil(annual/12);
 return {properties:rows.length,assets,platform,service,discountPercent,discount,netService,calls,annual,monthly,billedAnnual:monthly*12,review,grouped};
}
// Draft server-side preflight, NOT a checkout endpoint. Never accept these records directly from a browser.
// The eventual authenticated server must load this record from the database, verify manager membership,
// and derive the expected account and currency from its own configuration.
function prepareCheckout(record, context) {
 if (!record || !context || !context.managerVerified || !context.orgId ||
     record.orgId !== context.orgId || record.state !== 'approved' ||
     record.termsAccepted !== true || record.requiresReview !== false ||
     record.currency !== 'gbp' || !record.quoteId || !record.version ||
     !Number.isSafeInteger(record.expiresAt) || !Number.isSafeInteger(context.now) ||
     record.expiresAt <= context.now) throw Error('Membership is not eligible for checkout');
 if (record.groupedDiscountApproved !== true && record.groupedDiscountApproved !== false) throw Error('Unconfirmed discount');
 const calculated = quote(record.properties, record.annualCallouts, false, record.groupedDiscountApproved);
 if (!Number.isSafeInteger(record.monthlyPence) || record.monthlyPence !== calculated.monthly) throw Error('Price changed; approve a new quote');
 return {quoteId:record.quoteId, version:record.version, orgId:record.orgId, currency:'gbp', monthlyPence:calculated.monthly, interval:'month', annualCallouts:record.annualCallouts, propertyCount:calculated.properties, discountPercent:calculated.discountPercent};
}

export {prepareCheckout};
