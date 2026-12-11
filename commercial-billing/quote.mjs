// Commercial billing preparation only. Not connected to live checkout.
// Call only on the server using trusted property counts and approval flags.
// VAT, contract acceptance, capacity, ownership and payment must be verified separately.
// Never accept client-submitted totals or approval flags as authoritative.
export function calculateCommercialQuote(rows, callouts, {reviewRequired=false, grouped=false, groupedDiscountApproved=false}={}) {
  const rates = {gas:8000,lpg:8000,oil:11000,cylinder:9000};
  if (!Array.isArray(rows)||rows.length<1||rows.length>100||!Number.isInteger(callouts)||callouts<0||callouts>20) throw new Error("Invalid portfolio or allowance");
  if ([reviewRequired,grouped,groupedDiscountApproved].some(x=>typeof x!=="boolean")) throw new Error("Invalid review flags");
  let service=0, assets=0;
  for(const row of rows){
    if(!row||typeof row!=="object"||Array.isArray(row)) throw new Error("Invalid property");
    for(const key of Object.keys(rates)){
      const n=row[key]; if(!Number.isInteger(n)||n<0||n>20) throw new Error("Invalid appliance quantity");
      service+=n*rates[key]; assets+=n;
    }
  }
  const platform=2900+Math.max(0,Math.min(rows.length,50)-25)*80+Math.max(0,rows.length-50)*60;
  const eligibleDiscount=grouped&&!reviewRequired?(assets>=25?10:assets>=10?5:0):0;
  const discountPercent=groupedDiscountApproved?eligibleDiscount:0;
  const discount=Math.floor(service*discountPercent/100);
  const calls=callouts*6000;
  const annual=platform*12+service-discount+calls;
  const monthly=Math.ceil(annual/12);
  return {properties:rows.length,assets,platform,service,eligibleDiscount,discountPercent,discount,calls,annual,monthly,billedAnnual:monthly*12,checkoutEligible:!reviewRequired&&(!eligibleDiscount||groupedDiscountApproved)};
}
