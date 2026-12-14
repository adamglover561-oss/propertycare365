// Framework-independent billing handlers. Runtime adapters are in runtime.ts.
export const PORTAL_ORIGIN = 'https://propertycare360-commercial.onrender.com';
export const SITE_ORIGIN = 'https://propertycare360-commercial-website.onrender.com';
export const PRODUCTION_PROJECT_URL = 'https://banoyvyvkbnpbkwktoyo.supabase.co';
export const SANDBOX_PROJECT_URL = 'https://enswcgozxupywqxpvits.supabase.co';
export const SANDBOX_PORTAL_ORIGIN = 'https://propertycare360-business-testing.onrender.com';
export const SANDBOX_PORTAL_PATH = '/business-preview/billing/';
export const SANDBOX_TERMS_URL = SANDBOX_PORTAL_ORIGIN + SANDBOX_PORTAL_PATH + 'terms.html';
const TERMS_ORIGINS = new Set([SITE_ORIGIN, 'https://commercial.propertycare360.co.uk']);
const PRODUCTION = Object.freeze({origin:PORTAL_ORIGIN,path:'/'});
const SANDBOX = Object.freeze({origin:SANDBOX_PORTAL_ORIGIN,path:SANDBOX_PORTAL_PATH});
export const APP = 'pc360_commercial';
export const API_VERSION = '2026-11-18.endive';
const INTEGRATION_IDENTIFIER = 'pc360-commercial-subscriptions-yqyyzfam';
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const EVENTS = new Set(['checkout.session.completed','checkout.session.expired','checkout.session.async_payment_succeeded','checkout.session.async_payment_failed','customer.subscription.created','customer.subscription.updated','customer.subscription.deleted','invoice.paid','invoice.payment_failed','invoice.updated','invoice.voided','invoice.marked_uncollectible']);
const id = x => typeof x === 'string' ? x : x?.id;
export class PublicError extends Error {
  constructor(status, code, message) { super(message); this.status = status; this.code = code; }
}
const fail = (status, code, message) => { throw new PublicError(status, code, message); };
export function quote(selections) {
  const p = selections;
  if (!p || typeof p !== 'object' || Array.isArray(p) || Object.keys(p).some(k=>!['v','plan','rows','calls','service','grouped','review'].includes(k)) || p.v !== 1 || !['essential','professional','premium','custom'].includes(p.plan) || !Array.isArray(p.rows) || p.rows.length<1 || p.rows.length>100 || !Number.isInteger(p.calls) || p.calls<0 || p.calls>20 || ['service','grouped','review'].some(k=>typeof p[k]!=='boolean')) fail(422,'invalid_estimate','Check your saved estimate and try again.');
  const counts=[0,0,0,0];
  for(const row of p.rows) {
    if(!Array.isArray(row) || row.length!==4 || row.some(n=>!Number.isInteger(n)||n<0||n>20)) fail(422,'invalid_estimate','Check the appliance quantities in your saved estimate.');
    row.forEach((n,i)=>counts[i]+=n);
  }
  const assets=counts.reduce((a,b)=>a+b,0);
  const platform=p.rows.length<=5?1499:p.rows.length<=15?2499:2900+Math.max(0,Math.min(p.rows.length,50)-25)*80+Math.max(0,p.rows.length-50)*60;
  const servicing=p.service?counts.reduce((s,n,i)=>s+n*[8000,8000,11000,9000][i],0):0;
  const discount=p.service&&p.grouped&&!p.review?(assets>=25?10:assets>=10?5:0):0;
  return {monthly_pence:Math.ceil((platform*12+servicing-Math.floor(servicing*discount/100)+p.calls*6000)/12), standard_pence:Math.ceil((platform*12+servicing+p.calls*6000)/12), discount, counts, properties:p.rows.length};
}
function stripeKeyMode(key) {
  return /^(sk|rk)_live_/.test(key||'')?true:/^(sk|rk)_test_/.test(key||'')?false:null;
}
function billingEnvironment(c) {
  // SUPABASE_URL is supplied by the runtime, never by the caller. Bootstrap is
  // confined to the existing staging project and cannot be used with live keys.
  if(c.projectUrl===SANDBOX_PROJECT_URL && c.sandboxBootstrap===true && c.livemode===false && stripeKeyMode(c.secretKey)===false && /^acct_[A-Za-z0-9]+$/.test(c.accountId||'')) return SANDBOX;
  if(c.projectUrl===PRODUCTION_PROJECT_URL && c.sandboxBootstrap!==true) return PRODUCTION;
  return null;
}
function providerEnvironmentValid(c) {
  const environment=billingEnvironment(c);
  // Keep production readiness/status readable before keys are configured, while
  // every provider operation is live-only there and test-only in staging.
  return environment===SANDBOX || (environment===PRODUCTION && c.livemode===true && stripeKeyMode(c.secretKey)===true);
}
function validTerms(url,c) {
  try { const u=new URL(url); return (TERMS_ORIGINS.has(u.origin) || (billingEnvironment(c)===SANDBOX && url===SANDBOX_TERMS_URL)) && u.pathname.startsWith('/') && !u.username && !u.password && !u.hash; } catch { return false; }
}
function billingReturnUrl(c,state,org) {
  const environment=billingEnvironment(c);
  if(!environment) fail(503,'billing_environment_invalid','Billing is not configured for this environment.');
  // The org was authorized by the handler; this is navigation context, never proof of payment.
  const url=new URL(environment.path,environment.origin);
  url.search=new URLSearchParams({customer:'1',billing:state,billing_org:org}).toString();
  return url.href;
}
export function configured(c) {
  const environment=billingEnvironment(c);
  return providerEnvironmentValid(c) && c.enabled===true && c.taxMode==='none' && typeof c.livemode==='boolean' && /^acct_[A-Za-z0-9]+$/.test(c.accountId||'') && !!c.secretKey && !!c.webhookSecret && !!c.productId && !!c.portalConfiguration && !!c.termsVersion && validTerms(c.termsUrl,c) && (c.sandboxVerified===true || environment===SANDBOX);
}
function managementConfigured(c) {
  return providerEnvironmentValid(c) && /^acct_[A-Za-z0-9]+$/.test(c.accountId||'') && !!c.portalConfiguration;
}
function json(data,status=200,origin,allowedOrigin) {
  const headers={'Content-Type':'application/json','Cache-Control':'no-store','Vary':'Origin'};
  if(origin && origin===allowedOrigin) Object.assign(headers,{'Access-Control-Allow-Origin':origin,'Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info','Access-Control-Allow-Methods':'POST, OPTIONS'});
  return new Response(JSON.stringify(data),{status,headers});
}
function errorResponse(error,origin,allowedOrigin) {
  if(error instanceof PublicError) return json({error:error.code,message:error.message},error.status,origin,allowedOrigin);
  // No raw provider errors, request body, bearer credentials, or Stripe secrets in logs/responses.
  return json({error:'temporarily_unavailable',message:'This could not be confirmed. Refresh your membership status before trying again.'},503,origin,allowedOrigin);
}
function validateBody(body) {
  if(!body || typeof body!=='object' || Array.isArray(body) || Object.keys(body).some(k=>!['action','org_id','request_id','accepted_terms_version'].includes(k)) || !['status','checkout','portal','close_checkout'].includes(body.action) || !UUID.test(body.org_id||'')) fail(400,'invalid_request','Invalid membership request.');
  if(body.action!=='status' && !UUID.test(body.request_id||'')) fail(400,'request_id_required','A valid request identifier is required.');
}
function quoteKey(p) {
  if(!p||!Array.isArray(p.rows))return null;
  return JSON.stringify([p.v,p.service,p.calls,p.grouped,p.review,p.rows.map(row=>JSON.stringify(row)).sort()]);
}
function closable(c,billing,attempt,user,org) {
  return !!attempt && attempt.user_id===user.id && attempt.org_id===org && billing?.org_id===org &&
    billing.active_attempt_id===attempt.id && billing.stripe_account_id===c.accountId && billing.livemode===c.livemode &&
    (!billing.stripe_subscription_id || ['canceled','incomplete_expired'].includes(billing.subscription_status)) &&
    attempt.status==='open' && !!attempt.stripe_session_id && !attempt.stripe_subscription_id &&
    attempt.account_id===c.accountId && attempt.product_id===c.productId && attempt.livemode===c.livemode;
}
async function closeCheckout(deps,c,user,body,billing) {
  // Only the initiating manager may close this exact unpaid session. An expiry
  // only frees the local attempt after Stripe itself confirms the final state.
  if(!billing||billing.active_attempt_id!==body.request_id)fail(409,'checkout_changed','Refresh your quote and check the current checkout.');
  const attempt=await deps.attempt(body.request_id);
  if(!closable(c,billing,attempt,user,body.org_id))fail(409,'checkout_changed','That checkout cannot be closed. Refresh membership status.');
  let session=await deps.stripe.getSession(attempt.stripe_session_id);
  validateSession(session,attempt,c);
  if(session.status==='open' && session.payment_status==='unpaid' && !session.subscription) {
    try {
      session=await deps.stripe.expireSession(attempt.stripe_session_id,{idempotencyKey:'pc360-close-'+attempt.id});
    } catch {
      // A payment, another expiry or a timeout may have raced the request.
      session=await deps.stripe.getSession(attempt.stripe_session_id);
    }
    validateSession(session,attempt,c);
  }
  if(session.status!=='expired'||session.subscription||session.payment_status!=='unpaid')
    fail(409,'checkout_changed','The earlier checkout has not been confirmed closed. Refresh membership status before paying.');
  await deps.attachSession(attempt,session);
  return {status:'expired'};
}
function publicStatus(c,billing,eligibility,pending,now,user,org) {
  const enabled=configured(c);
  const paidUntil=billing?.paid_until ? Date.parse(billing.paid_until) : 0;
  const existing=!!billing?.stripe_subscription_id && !['canceled','incomplete_expired'].includes(billing.subscription_status);
  const processing=!existing&&pending?.status==='complete'&&(!billing?.stripe_subscription_id||billing.stripe_subscription_id!==pending.stripe_subscription_id||billing.subscription_status==='none');
  const reconciliation=!existing&&pending?.status==='pending'&&!pending.stripe_session_id&&now-Date.parse(pending.created_at)>23*3600000;
  const reasons=[...(existing?['subscription_exists']:processing?['payment_processing']:reconciliation?['checkout_reconciliation_required']:[]),...eligibility.reasons];
  const resumable=!existing&&!processing&&!reconciliation&&pending&&['pending','open'].includes(pending.status);
  const outstanding=resumable||processing||reconciliation;
  // The editable estimate is not the subscribed price. Only use the immutable
  // attempt that actually belongs to this stored Stripe subscription/account.
  const subscriptionAmount=!!billing?.stripe_subscription_id && pending?.id===billing.active_attempt_id && pending.org_id===billing.org_id && pending.stripe_subscription_id===billing.stripe_subscription_id && pending.account_id===billing.stripe_account_id && pending.livemode===billing.livemode && pending.currency==='gbp' && Number.isSafeInteger(pending.monthly_pence) && pending.monthly_pence>0 ? pending.monthly_pence : null;
  return {enabled,eligible:enabled&&reasons.length===0,
    monthly_pence:eligibility.monthly_pence,currency:'GBP',vat_pence:0,tax_mode:'none',
    subscription_monthly_pence:subscriptionAmount,
    reasons:enabled?reasons:['checkout_not_enabled',...reasons],
    subscription_status:billing?.subscription_status||'none',
    membership_active:billing?.membership_active===true && paidUntil>now,
    paid_until:billing?.paid_until||null,cancel_at_period_end:billing?.cancel_at_period_end||false,
    can_manage_billing:managementConfigured(c)&&!!billing?.stripe_customer_id,
    checkout_request_id:resumable?pending.id:null,
    checkout_matches_quote:resumable?!!eligibility.snapshot?.selections && pending.monthly_pence===eligibility.monthly_pence && quoteKey(eligibility.snapshot.selections)===quoteKey(pending.selections):null,
    can_close_checkout:enabled&&!!resumable&&closable(c,billing,pending,user,org),
    checkout_status:processing?'processing':reconciliation?'reconciliation_required':resumable?pending.status:null,
    checkout_monthly_pence:outstanding?pending.monthly_pence:null,
    checkout_terms_version:outstanding?pending.terms_version:null,
    checkout_terms_url:outstanding&&validTerms(pending.terms_url,c)?pending.terms_url:null,
    terms_url:validTerms(c.termsUrl,c)?c.termsUrl:null,terms_version:c.termsVersion||null};
}
async function eligible(deps,user,org) {
  const snapshot=await deps.readQuote(user,org);
  if(!snapshot?.selections) return {reasons:['save_estimate'],monthly_pence:null};
  const local=quote(snapshot.selections), server=snapshot.quote;
  if(server?.status!=='estimate_only' || server.currency!=='GBP' || local.monthly_pence!==server.monthly_estimate_pence || local.standard_pence!==server.monthly_standard_pence || local.discount!==server.conditional_discount_pct) fail(409,'estimate_changed','Refresh and save your estimate before continuing.');
  const reasons=[];
  if(!server.portfolio_counts_match) reasons.push('add_matching_properties');
  if(snapshot.selections.review || server.specialist_review_requested) reasons.push('specialist_review_required');
  if(snapshot.selections.service && !local.counts.some(n=>n>0)) reasons.push('add_service_appliances');
  if(local.discount>0 || (snapshot.selections.service && snapshot.selections.grouped)) reasons.push('discount_approval_required');
  return {reasons,monthly_pence:local.monthly_pence,snapshot};
}
async function checkStripe(deps,c,creatingPayment=true) {
  if(!providerEnvironmentValid(c)) fail(503,'payments_unavailable','Payments are not available. Your estimate is still saved.');
  const account=await deps.stripe.account();
  if(account.id!==c.accountId || (creatingPayment&&!account.charges_enabled)) fail(503,'payments_unavailable','Payments are not available. Your estimate is still saved.');
  // Keys and product must both be for the explicitly configured test/live environment.
  const keyMode=stripeKeyMode(c.secretKey);
  if(keyMode!==c.livemode) fail(503,'payments_unavailable','Payments are not available. Your estimate is still saved.');
  if(creatingPayment) {
    const product=await deps.stripe.product(c.productId);
    if(product.id!==c.productId || product.livemode!==c.livemode || !product.active || product.metadata?.app!==APP) fail(503,'payments_unavailable','Payments are not available. Your estimate is still saved.');
  }
}
function checkoutParams(c,user,body,e,billing,now) {
  const metadata={app:APP,org_id:body.org_id,attempt_id:body.request_id,terms_version:c.termsVersion,monthly_pence:String(e.monthly_pence)};
  // Eligible payment methods come from Stripe settings.
  return {mode:'subscription',ui_mode:'hosted_page',integration_identifier:INTEGRATION_IDENTIFIER,
    line_items:[{price_data:{currency:'gbp',unit_amount:e.monthly_pence,product:c.productId,recurring:{interval:'month'},tax_behavior:'exclusive'},quantity:1}],
    subscription_data:{billing_mode:{type:'flexible'},metadata,default_tax_rates:[]},
    automatic_tax:{enabled:false},allow_promotion_codes:false,
    consent_collection:{terms_of_service:'required'},
    custom_text:{terms_of_service_acceptance:{message:`I agree to the [Commercial membership terms](${c.termsUrl}). No VAT is added.`}},
    client_reference_id:body.request_id,metadata,
    success_url:billingReturnUrl(c,'success',body.org_id),cancel_url:billingReturnUrl(c,'cancelled',body.org_id),
    // A full hour leaves margin above Stripe's 30-minute minimum during network transit.
    expires_at:Math.floor(now/1000)+3600,
    ...(billing?.stripe_customer_id?{customer:billing.stripe_customer_id}:{customer_email:user.email})};
}
function validateSession(session,attempt,c) {
  if(session.livemode!==c.livemode || session.mode!=='subscription' || session.metadata?.app!==APP || session.metadata?.org_id!==attempt.org_id || session.metadata?.attempt_id!==attempt.id || session.client_reference_id!==attempt.id || (session.currency && session.currency!=='gbp') || (session.amount_total!==null && session.amount_total!==undefined && session.amount_total!==attempt.monthly_pence) || (attempt.stripe_session_id && attempt.stripe_session_id!==session.id) || (session.total_details?.amount_tax||0)!==0 || (session.total_details?.amount_discount||0)!==0) fail(409,'billing_mismatch','Payment details need review. No new payment has been started.');
  if(session.url) { const u=new URL(session.url); if(u.protocol!=='https:' || u.hostname!=='checkout.stripe.com') fail(503,'invalid_checkout_url','Checkout is unavailable.'); }
}
function validateAttemptEnvironment(attempt,c,creatingPayment=true) {
  if(attempt.account_id!==c.accountId || attempt.livemode!==c.livemode || (creatingPayment&&attempt.product_id!==c.productId)) fail(409,'billing_environment_changed','The earlier checkout needs review before it can continue.');
}
async function continueCheckout(deps,c,attempt) {
  validateAttemptEnvironment(attempt,c);
  let session;
  if(attempt.stripe_session_id) session=await deps.stripe.getSession(attempt.stripe_session_id);
  else {
    // Stripe may evict idempotency records after 24h. Unknown outcomes are never re-created after this bound.
    if(deps.now()-Date.parse(attempt.created_at)>23*3600000) fail(409,'reconciliation_required','An earlier payment request needs checking before another can start.');
    session=await deps.stripe.createSession(attempt.params,{idempotencyKey:'pc360-checkout-'+attempt.id});
  }
  validateSession(session,attempt,c);
  await deps.attachSession(attempt,session);
  if(session.status==='expired') return {status:'expired',message:'That checkout has expired. Refresh your estimate and start again.'};
  if(session.status==='complete') return {status:'processing',message:'Payment was submitted. Refresh membership status to confirm activation.'};
  if(session.status!=='open' || !session.url) fail(503,'checkout_pending','Checkout is still being checked. Refresh membership status.');
  return {status:'checkout',url:session.url,request_id:attempt.id,monthly_pence:attempt.monthly_pence,currency:'GBP',vat_pence:0};
}
export function customerHandler(deps,c) {
  return async request => {
    const origin=request.headers.get('origin');
    const environment=billingEnvironment(c);
    const respond=(data,status=200)=>json(data,status,origin,environment?.origin);
    try {
      if(!environment) fail(503,'billing_environment_invalid','Billing is not configured for this environment.');
      if(origin && origin!==environment.origin) fail(403,'origin_denied','This origin cannot access membership billing.');
      if(request.method==='OPTIONS') return respond({});
      if(request.method!=='POST') fail(405,'method_not_allowed','Use POST.');
      const raw=await request.text();if(raw.length>4096) fail(413,'request_too_large','Request too large.');
      let body;try{body=JSON.parse(raw);}catch{fail(400,'invalid_request','Invalid membership request.');}
      validateBody(body);
      const user=await deps.authenticate(request.headers.get('authorization'));
      if(!user?.id || !user.email_confirmed_at || !user.email) fail(401,'sign_in_required','Sign in with a verified email address to continue.');
      if(!await deps.isManager(user,body.org_id)) fail(403,'manager_required','Manager access to this business is required.');
      const billing=await deps.billing(body.org_id);
      if(body.action==='status') {
        let e;try {e=await eligible(deps,user,body.org_id);}catch{e={reasons:['estimate_unavailable'],monthly_pence:null};}
        const pending=billing?.active_attempt_id?await deps.attempt(billing.active_attempt_id):null;
        if(pending && pending.org_id!==body.org_id) fail(409,'billing_mismatch','Membership details need review.');
        return respond(publicStatus(c,billing,e,pending,deps.now(),user,body.org_id));
      }
      if(body.action==='portal') {
        if(!managementConfigured(c)) fail(503,'billing_unavailable','Billing management is temporarily unavailable. Contact support if you need help.');
        await checkStripe(deps,c,false);
        if(!billing?.stripe_customer_id) fail(409,'no_subscription','There is no billing account for this business yet.');
        const portalConfig=await deps.stripe.portalConfiguration(c.portalConfiguration);
        if(portalConfig.id!==c.portalConfiguration || portalConfig.livemode!==c.livemode || portalConfig.active!==true || portalConfig.features?.subscription_update?.enabled!==false || portalConfig.features?.subscription_cancel?.enabled!==false) fail(503,'billing_unavailable','Billing management is temporarily unavailable. Contact support if you need help.');
        const params={customer:billing.stripe_customer_id,configuration:c.portalConfiguration,return_url:billingReturnUrl(c,'return',body.org_id)};
        const operation=await deps.claimPortal(body.org_id,user.id,body.request_id,params);
        // Reuse only for immediate network retries. A later click needs a fresh request UUID.
        if(deps.now()-Date.parse(operation.created_at)>5*60000) fail(409,'portal_expired','Open billing again to request a fresh link.');
        if(operation.result_url) return respond({url:operation.result_url});
        const portal=await deps.stripe.createPortal(operation.params,{idempotencyKey:'pc360-portal-'+operation.id});
        const url=new URL(portal.url);if(url.protocol!=='https:'||url.hostname!=='billing.stripe.com') fail(503,'invalid_portal_url','Billing is unavailable.');
        await deps.savePortal(operation,portal.url);
        return respond({url:portal.url});
      }
      if(!configured(c)) fail(503,'checkout_not_enabled','Online payments are not enabled yet. Your estimate is saved; no payment has been taken.');
      await checkStripe(deps,c);
      if(body.action==='close_checkout') return respond(await closeCheckout(deps,c,user,body,billing));
      // A completed request replays its original result, even if its draft has since changed.
      const previous=await deps.attempt(body.request_id);
      if(previous) {
        if(previous.org_id!==body.org_id) fail(403,'request_mismatch','This request belongs to another business.');
        return respond(await continueCheckout(deps,c,previous));
      }
      if(billing?.stripe_subscription_id && !['canceled','incomplete_expired'].includes(billing.subscription_status)) fail(409,'subscription_exists','This business already has a subscription. Manage its billing instead.');
      if(body.accepted_terms_version!==c.termsVersion) fail(422,'terms_required','Read and accept the current Commercial membership terms before paying.');
      const e=await eligible(deps,user,body.org_id);
      if(e.reasons.length) return respond({error:'estimate_not_ready',reasons:e.reasons,message:'Complete the membership details before paying.'},409);
      const params=checkoutParams(c,user,body,e,billing,deps.now());
      const attempt=await deps.claimCheckout({id:body.request_id,org_id:body.org_id,user_id:user.id,monthly_pence:e.monthly_pence,selections:e.snapshot.selections,draft_updated_at:e.snapshot.updated_at,params,terms_version:c.termsVersion,terms_url:c.termsUrl,account_id:c.accountId,livemode:c.livemode,product_id:c.productId});
      return respond(await continueCheckout(deps,c,attempt));
    } catch(error) { return errorResponse(error,origin,environment?.origin); }
  };
}
function invoiceSubscription(invoice) { return id(invoice?.parent?.subscription_details?.subscription); }
function subscriptionSnapshot(subscription,attempt,c,now) {
  const m=subscription.metadata||{},items=subscription.items?.data||[],item=items[0],price=item?.price,invoice=subscription.latest_invoice;
  if(m.app!==APP || m.org_id!==attempt.org_id || m.attempt_id!==attempt.id || m.terms_version!==attempt.terms_version || m.monthly_pence!==String(attempt.monthly_pence) || subscription.livemode!==c.livemode || items.length!==1 || item.quantity!==1 || price?.unit_amount!==attempt.monthly_pence || price?.currency!=='gbp' || id(price?.product)!==attempt.product_id || price?.recurring?.interval!=='month' || price?.recurring?.interval_count!==1 || (subscription.default_tax_rates||[]).length || subscription.automatic_tax?.enabled || (subscription.discounts||[]).length || (item.tax_rates||[]).length) fail(409,'billing_mismatch','Subscription details need review.');
  if(!id(subscription.customer) || (attempt.stripe_subscription_id && attempt.stripe_subscription_id!==subscription.id)) fail(409,'billing_mismatch','Subscription reference mismatch.');
  if(invoice && typeof invoice==='object') {
    if(invoiceSubscription(invoice)!==subscription.id || id(invoice.customer)!==id(subscription.customer) || invoice.livemode!==c.livemode || invoice.currency!=='gbp' || invoice.total!==attempt.monthly_pence || (invoice.total_taxes||[]).some(x=>x.amount!==0) || (invoice.total_discount_amounts||[]).some(x=>x.amount!==0)) fail(409,'billing_mismatch','Invoice details need review.');
  }
  const end=item.current_period_end;
  const paidPeriod=invoice?.lines?.has_more===false && invoice.lines.data?.some(line=>line.parent?.subscription_item_details?.subscription_item===item.id && line.period?.end===end && line.period?.start===item.current_period_start && line.amount===attempt.monthly_pence);
  const paid=subscription.status==='active' && !subscription.pause_collection && invoice?.status==='paid' && invoice.amount_paid===attempt.monthly_pence && invoice.amount_remaining===0 && paidPeriod && Number.isSafeInteger(end) && end*1000>now;
  return {stripe_subscription_id:subscription.id,stripe_customer_id:id(subscription.customer),subscription_status:subscription.status,membership_active:paid,paid_until:paid?new Date(end*1000).toISOString():null,cancel_at_period_end:subscription.cancel_at_period_end===true,latest_invoice_id:id(invoice)||null,invoice_status:typeof invoice==='object'?invoice?.status||null:null};
}
export function webhookHandler(deps,c) {
  return async request => {
    try {
      if(request.method!=='POST') fail(405,'method_not_allowed','Use POST.');
      if(!billingEnvironment(c)) fail(503,'billing_environment_invalid','Billing is not configured for this environment.');
      if(!providerEnvironmentValid(c) || !c.webhookSecret || !c.accountId) fail(503,'webhook_unconfigured','Webhook is not configured.');
      const raw=await request.text();if(raw.length>1024*1024) fail(413,'request_too_large','Request too large.');
      let event;try{event=await deps.stripe.verifyEvent(raw,request.headers.get('stripe-signature'),c.webhookSecret);}catch{fail(400,'invalid_signature','Invalid webhook signature.');}
      if(event.livemode!==c.livemode || (event.account && event.account!==c.accountId)) fail(400,'wrong_environment','Webhook environment mismatch.');
      if(!EVENTS.has(event.type)) return json({received:true,ignored:true});
      await checkStripe(deps,c,false);
      const object=event.data?.object;
      let subId,session,sessionAttempt;
      if(event.type.startsWith('checkout.session.')) {
        session=await deps.stripe.getSession(object.id);
        if(session.metadata?.app!==APP) return json({received:true,ignored:true});
        if(typeof session.metadata?.attempt_id!=='string' || !UUID.test(session.metadata.attempt_id)) return json({received:true,ignored:true});
        const attempt=await deps.attempt(session.metadata?.attempt_id);
        if(!attempt) fail(503,'record_not_ready','Checkout record is not ready.');
        validateAttemptEnvironment(attempt,c,false);
        validateSession(session,attempt,c);
        sessionAttempt=attempt;
        subId=id(session.subscription);
        if(!subId) {
          if(session.status==='expired') {
            const before=await deps.billing(attempt.org_id);
            if(before?.stripe_customer_id && id(session.customer) && before.stripe_customer_id!==id(session.customer)) fail(409,'billing_mismatch','Customer reference mismatch.');
            await deps.attachSession(attempt,session);
            await deps.markExpired(attempt,event.id);
            return json({received:true});
          }
          fail(503,'subscription_pending','Subscription is not ready.');
        }
      } else if(event.type.startsWith('invoice.')) {
        // The delivered invoice may be old; use only its subscription ID to locate the owning object.
        const invoice=await deps.stripe.getInvoice(object.id);
        subId=invoiceSubscription(invoice);
        if(!subId) return json({received:true,ignored:true});
      } else subId=object.id;
      for(let retry=0;retry<3;retry++) {
        // Read CAS version BEFORE retrieving Stripe, so concurrent handlers cannot apply a stale fetch.
        const reference=await deps.stripe.getSubscription(subId);
        if(reference.metadata?.app!==APP) return json({received:true,ignored:true});
        if(typeof reference.metadata?.attempt_id!=='string' || !UUID.test(reference.metadata.attempt_id)) return json({received:true,ignored:true});
        if(sessionAttempt && reference.metadata.attempt_id!==sessionAttempt.id) fail(409,'billing_mismatch','Checkout and subscription references do not match.');
        const attempt=await deps.attempt(reference.metadata?.attempt_id);
        if(!attempt) fail(503,'record_not_ready','Subscription record is not ready.');
        validateAttemptEnvironment(attempt,c,false);
        const before=await deps.billing(attempt.org_id);
        const subscription=await deps.stripe.getSubscription(subId);
        if(subscription.metadata?.app!==APP || typeof subscription.metadata?.attempt_id!=='string' || !UUID.test(subscription.metadata.attempt_id)) return json({received:true,ignored:true});
        const state=subscriptionSnapshot(subscription,attempt,c,deps.now());
        if(reference.id!==subId || subscription.id!==subId) fail(409,'billing_mismatch','Subscription reference mismatch.');
        if(before?.stripe_customer_id && before.stripe_customer_id!==state.stripe_customer_id) fail(409,'billing_mismatch','Customer reference mismatch.');
        if(session && (sessionAttempt.id!==attempt.id || id(session.subscription)!==state.stripe_subscription_id || id(session.customer)!==state.stripe_customer_id)) fail(409,'billing_mismatch','Checkout and subscription references do not match.');
        const result=await deps.applyEvent({event_id:event.id,event_type:event.type,attempt_id:attempt.id,org_id:attempt.org_id,expected_version:before?.version||0,state});
        if(result==='applied'||result==='duplicate') {
          // The CAS update records validated customer/subscription IDs first.
          // A retry can finish a missing session attachment after a DB timeout,
          // without resetting the CAS version after fetching Stripe state.
          if(session && !attempt.stripe_session_id) await deps.attachSession(attempt,session);
          return json({received:true});
        }
        if(result!=='conflict') fail(503,'record_not_ready','Subscription update is not ready.');
      }
      fail(503,'retry_update','Subscription changed while updating. Retry this event.');
    } catch(error) { return errorResponse(error); }
  };
}
