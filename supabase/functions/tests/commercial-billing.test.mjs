import test from 'node:test';
import assert from 'node:assert/strict';
import {customerHandler,webhookHandler,quote,APP,PORTAL_ORIGIN,PublicError} from '../shared/core.mjs';

const ORG='10000000-0000-4000-8000-000000000001', OTHER='10000000-0000-4000-8000-000000000002';
const REQUEST='20000000-0000-4000-8000-000000000001', REQUEST2='20000000-0000-4000-8000-000000000002';
const USER='30000000-0000-4000-8000-000000000001';
const clone=x=>structuredClone(x);
const selection=()=>({v:1,plan:'custom',rows:[[6,0,0,0]],calls:5,service:true,grouped:false,review:false});
const config=()=>({enabled:true,sandboxVerified:true,taxMode:'none',accountId:'acct_example',livemode:false,secretKey:'sk_test_MOCK_ONLY',webhookSecret:'whsec_MOCK_ONLY',productId:'pc360_commercial_membership',portalConfiguration:'bpc_example',termsVersion:'fixture-v1',termsUrl:'https://propertycare360-commercial-website.onrender.com/terms.html'});
function fixture() {
  const f={now:Date.now(),selections:selection(),manager:true,verified:true,authenticated:true,attempts:new Map(),accounts:new Map(),sessions:new Map(),events:new Set(),portalOperations:new Map(),stripeCreateCalls:[],actualSessions:0,subscription:null,getSubscriptionCalls:0,loseSessionResponse:false,failAttach:false,beforeCreateSave:null,onApply:null};
  const deps={
    now:()=>f.now,
    authenticate:async()=>f.authenticated?{id:USER,email:'test@example.invalid',email_confirmed_at:f.verified?'2026-01-01':null}:null,
    isManager:async(_u,org)=>f.manager&&org===ORG,
    billing:async org=>clone(f.accounts.get(org)||null),
    readQuote:async()=>{
      if(!f.selections) return null;
      const q=quote(f.selections);
      return {selections:clone(f.selections),updated_at:'2026-12-11T20:00:00Z',quote:{status:'estimate_only',currency:'GBP',monthly_estimate_pence:q.monthly_pence,monthly_standard_pence:q.standard_pence,conditional_discount_pct:q.discount,portfolio_counts_match:f.countsMatch!==false,specialist_review_requested:f.selections.review,...f.serverOverride}};
    },
    attempt:async request=>clone(f.attempts.get(request)||null),
    claimCheckout:async attempt=>{
      const prev=f.attempts.get(attempt.id);if(prev)return clone(prev);
      const billing=f.accounts.get(attempt.org_id);
      if(billing?.active_attempt_id) throw new PublicError(409,'checkout_in_progress','Checkout already in progress.');
      const row={...clone(attempt),currency:'gbp',created_at:new Date(f.now).toISOString(),stripe_session_id:null,stripe_subscription_id:null,status:'pending'};
      f.attempts.set(row.id,row);f.accounts.set(row.org_id,{org_id:row.org_id,stripe_account_id:row.account_id,livemode:row.livemode,active_attempt_id:row.id,version:1,subscription_status:'none'});
      return clone(row);
    },
    attachSession:async(attempt,session)=>{
      if(f.failAttach){f.failAttach=false;throw Error('DB timeout');}
      const a=f.attempts.get(attempt.id);assert.ok(a,'operation exists before session is attached');
      a.stripe_session_id=session.id;a.stripe_subscription_id=session.subscription||a.stripe_subscription_id;a.status=a.status==='complete'?'complete':session.status;
      const b=f.accounts.get(a.org_id);b.stripe_customer_id ||= session.customer;b.version++;
    },
    markExpired:async(a,event)=>{f.attempts.get(a.id).status='expired';f.events.add(event);},
    applyEvent:async e=>{
      if(f.events.has(e.event_id))return 'duplicate';
      const b=f.accounts.get(e.org_id);
      if(f.onApply){const cb=f.onApply;f.onApply=null;await cb(e);}
      if(b.version!==e.expected_version)return 'conflict';
      Object.assign(b,clone(e.state),{version:b.version+1});
      Object.assign(f.attempts.get(e.attempt_id),{stripe_subscription_id:e.state.stripe_subscription_id,status:'complete'});
      f.events.add(e.event_id);return 'applied';
    },
    claimPortal:async(org,user,request,params)=>{
      if(!f.portalOperations.has(request))f.portalOperations.set(request,{id:request,org_id:org,user_id:user,params:clone(params),created_at:new Date(f.now).toISOString()});
      return clone(f.portalOperations.get(request));
    },
    savePortal:async(op,url)=>{f.portalOperations.get(op.id).result_url=url;},
    stripe:{
      account:async()=>({id:f.accountOverride||'acct_example',charges_enabled:true}),
      product:async()=>({id:'pc360_commercial_membership',livemode:false,active:true,metadata:{app:APP}}),
      createSession:async(params,opts)=>{
        f.stripeCreateCalls.push({params:clone(params),opts:clone(opts)});
        assert.ok(f.attempts.has(params.metadata.attempt_id),'durable attempt precedes Stripe call');
        const key=opts.idempotencyKey;
        let s=f.sessions.get(key);
        if(!s){f.actualSessions++;s={id:'cs_test_fixture',status:'open',livemode:false,mode:'subscription',currency:'gbp',amount_total:params.line_items[0].price_data.unit_amount,metadata:clone(params.metadata),client_reference_id:params.client_reference_id,url:'https://checkout.stripe.com/c/pay/cs_test_fixture',customer:null,subscription:null,total_details:{amount_tax:0,amount_discount:0}};f.sessions.set(key,s);}
        if(f.beforeCreateSave){const cb=f.beforeCreateSave;f.beforeCreateSave=null;await cb(s);}
        if(f.loseSessionResponse){f.loseSessionResponse=false;throw Error('Stripe timeout');}
        return clone(s);
      },
      getSession:async sessionId=>clone([...f.sessions.values()].find(s=>s.id===sessionId)),
      getSubscription:async()=>{f.getSubscriptionCalls++;return clone(f.subscription);},
      getInvoice:async()=>clone(f.subscription?.latest_invoice),
      createPortal:async(params,opts)=>{assert.equal(params.customer,'cus_fixture');assert.equal(opts.idempotencyKey,'pc360-portal-'+REQUEST2);return {url:'https://billing.stripe.com/p/session/example'};},
      portalConfiguration:async()=>({id:'bpc_example',livemode:false,active:true,features:{subscription_update:{enabled:false},subscription_cancel:{enabled:false}},...f.portalConfigOverride}),
      verifyEvent:async(raw,signature)=>{if(signature!=='fixture-valid')throw Error('Bad signature');return JSON.parse(raw);},
    }
  };
  f.deps=deps;f.config=config();f.customer=customerHandler(deps,f.config);f.webhook=webhookHandler(deps,f.config);
  return f;
}
function request(body,headers={}) {return new Request('https://example.invalid/billing',{method:'POST',headers:{authorization:'Bearer mock',origin:PORTAL_ORIGIN,'content-type':'application/json',...headers},body:JSON.stringify(body)});}
const checkoutBody=(extra={})=>({action:'checkout',org_id:ORG,request_id:REQUEST,accepted_terms_version:'fixture-v1',...extra});
async function call(f,body){const r=await f.customer(request(body));return {status:r.status,body:await r.json()};}
function event(type='invoice.paid',eventId='evt_fixture'){return {id:eventId,type,livemode:false,data:{object:{id:type.startsWith('checkout.')?'cs_test_fixture':type.startsWith('invoice.')?'in_fixture':'sub_fixture'}}};}
async function webhook(f,e=event(),signature='fixture-valid'){const r=await f.webhook(new Request('https://example.invalid/webhook',{method:'POST',headers:{'stripe-signature':signature},body:JSON.stringify(e)}));return {status:r.status,body:await r.json()};}
function setSubscription(f,status='active',invoiceStatus='paid') {
  const a=f.attempts.get(REQUEST),start=Math.floor(f.now/1000),end=start+30*86400;
  f.subscription={id:'sub_fixture',livemode:false,status,customer:'cus_fixture',metadata:clone(a.params.metadata),cancel_at_period_end:false,automatic_tax:{enabled:false},discounts:[],default_tax_rates:[],items:{data:[{id:'si_fixture',quantity:1,current_period_start:start,current_period_end:end,tax_rates:[],price:{id:'price_fixture',unit_amount:a.monthly_pence,currency:'gbp',product:a.product_id,recurring:{interval:'month',interval_count:1}}}]},latest_invoice:{id:'in_fixture',livemode:false,status:invoiceStatus,customer:'cus_fixture',currency:'gbp',total:a.monthly_pence,amount_paid:invoiceStatus==='paid'?a.monthly_pence:0,amount_remaining:invoiceStatus==='paid'?0:a.monthly_pence,total_taxes:[],total_discount_amounts:[],parent:{subscription_details:{subscription:'sub_fixture'}},lines:{has_more:false,data:[{amount:a.monthly_pence,parent:{subscription_item_details:{subscription_item:'si_fixture'}},period:{start,end}}]}}};
}
test('server price: screenshot £109.84, Greyhouse £94, no VAT',()=>{
  assert.equal(quote({...selection(),rows:[[1,0,0,0],[0,0,1,0],[0,0,0,1],[0,0,0,1]],calls:10}).monthly_pence,10984);
  assert.equal(quote(selection()).monthly_pence,9400);
});
test('quantity schema rejects negative, fractional, strings, extra fields and too many rows',()=>{
  for(const value of [-1,0.5,'1',21])assert.throws(()=>quote({...selection(),rows:[[value,0,0,0]]}));
  assert.throws(()=>quote({...selection(),rows:Array.from({length:101},()=>[0,0,0,0])}));
  assert.throws(()=>quote({...selection(),amount:1}));
});
test('status is authenticated and manager scoped',async()=>{
  const f=fixture();f.authenticated=false;assert.equal((await call(f,{action:'status',org_id:ORG})).status,401);
  f.authenticated=true;f.verified=false;assert.equal((await call(f,{action:'status',org_id:ORG})).status,401);
  f.verified=true;assert.equal((await call(f,{action:'status',org_id:OTHER})).status,403);
});
test('disabled checkout returns honest status and never calls Stripe',async()=>{
  const f=fixture();f.config.enabled=false;
  const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.body.enabled,false);assert.equal(s.body.vat_pence,0);assert.ok(s.body.reasons.includes('checkout_not_enabled'));
  assert.equal((await call(f,checkoutBody())).status,503);assert.equal(f.actualSessions,0);
});
test('missing secrets, sandbox proof or terms fail closed',async()=>{
  for(const key of ['secretKey','webhookSecret','termsVersion','termsUrl','portalConfiguration','sandboxVerified']){
    const f=fixture();f.config[key]='';assert.equal((await call(f,checkoutBody())).status,503,key);assert.equal(f.actualSessions,0);
  }
});
test('wrong account or live/test key mismatch fails closed',async()=>{
  const f=fixture();f.accountOverride='acct_wrong';assert.equal((await call(f,checkoutBody())).status,503);
  const g=fixture();g.config.livemode=true;assert.equal((await call(g,checkoutBody())).status,503);
});
test('client cannot tamper with price, org or eligibility',async()=>{
  const f=fixture();assert.equal((await call(f,checkoutBody({amount:1}))).status,400);
  assert.equal((await call(f,checkoutBody({org_id:OTHER}))).status,403);
  f.serverOverride={monthly_estimate_pence:1};assert.equal((await call(f,checkoutBody())).status,409);
  assert.equal(f.actualSessions,0);
});
test('requires saved/matching properties, blocks specialist and conditional discount',async()=>{
  for(const mutate of [f=>f.selections=null,f=>f.countsMatch=false,f=>f.selections.review=true,f=>{f.selections.rows=[[10,0,0,0]];f.selections.grouped=true;}]){
    const f=fixture();mutate(f);const r=await call(f,checkoutBody());assert.equal(r.status,409);assert.equal(f.actualSessions,0);
  }
});
test('current terms consent required; identifiers are not required',async()=>{
  const f=fixture();assert.equal((await call(f,checkoutBody({accepted_terms_version:'old'}))).status,422);
  const r=await call(f,checkoutBody());assert.equal(r.status,200);assert.equal(r.body.monthly_pence,9400);
  const p=f.stripeCreateCalls[0].params;assert.equal(p.mode,'subscription');assert.equal(p.ui_mode,'hosted_page');assert.deepEqual(p.automatic_tax,{enabled:false});assert.deepEqual(p.subscription_data.default_tax_rates,[]);assert.equal(p.line_items[0].price_data.unit_amount,9400);assert.equal(p.allow_promotion_codes,false);
  assert.equal('payment_method_types' in p,false);assert.equal(p.line_items[0].price_data.currency,'gbp');assert.match(p.integration_identifier,/^pc360-commercial-subscriptions-[a-z]{8}$/);
});
test('branded Commercial terms are accepted, lookalike and untrusted origins fail closed',async()=>{
  const f=fixture();f.config.termsUrl='https://commercial.propertycare360.co.uk/terms/';
  const status=await call(f,{action:'status',org_id:ORG});assert.equal(status.body.enabled,true);assert.equal(status.body.terms_url,f.config.termsUrl);
  assert.equal((await call(f,checkoutBody())).status,200);
  assert.ok(f.stripeCreateCalls[0].params.custom_text.terms_of_service_acceptance.message.includes(f.config.termsUrl));
  for(const url of ['https://commercial.propertycare360.co.uk.evil.invalid/terms/','http://commercial.propertycare360.co.uk/terms/','https://commercial.propertycare360.co.uk:8443/terms/','https://propertycare360.co.uk/terms/','https://user:pass@commercial.propertycare360.co.uk/terms/','https://commercial.propertycare360.co.uk/terms/#unapproved']){
    const g=fixture();g.config.termsUrl=url;assert.equal((await call(g,checkoutBody())).status,503,url);assert.equal(g.actualSessions,0,url);
  }
});
test('checkout return links preserve only authorized business context on the fixed portal origin',async()=>{
  const f=fixture();await call(f,checkoutBody());const params=f.stripeCreateCalls[0].params;
  for(const [field,state] of [['success_url','success'],['cancel_url','cancelled']]){
    const u=new URL(params[field]);assert.equal(u.origin,PORTAL_ORIGIN);assert.equal(u.pathname,'/');assert.equal(u.hash,'');
    assert.deepEqual([...u.searchParams],[['customer','1'],['billing',state],['billing_org',ORG]]);
  }
  const bad=await call(f,checkoutBody({request_id:REQUEST2,return_url:'https://evil.invalid'}));assert.equal(bad.status,400);
});
test('repeat request and timeout reuse the same immutable params and idempotency key',async()=>{
  const f=fixture();f.loseSessionResponse=true;
  assert.equal((await call(f,checkoutBody())).status,503);
  f.now+=1000;f.selections.calls=10;
  const r=await call(f,checkoutBody());assert.equal(r.status,200);assert.equal(r.body.monthly_pence,9400);assert.equal(f.actualSessions,1);
  assert.deepEqual(f.stripeCreateCalls[0],f.stripeCreateCalls[1]);
  await call(f,checkoutBody());assert.equal(f.actualSessions,1);assert.equal(f.stripeCreateCalls.length,2);
});
test('database save timeout does not start a second checkout',async()=>{
  const f=fixture();f.failAttach=true;
  assert.equal((await call(f,checkoutBody())).status,503);
  assert.equal((await call(f,checkoutBody())).status,200);assert.equal(f.actualSessions,1);
});
test('unknown outcome older than 23 hours never creates again',async()=>{
  const f=fixture();f.loseSessionResponse=true;await call(f,checkoutBody());f.now+=24*3600000;
  const r=await call(f,checkoutBody());assert.equal(r.status,409);assert.equal(r.body.error,'reconciliation_required');assert.equal(f.stripeCreateCalls.length,1);
});
test('concurrent requests cannot create two org subscriptions',async()=>{
  const f=fixture();const responses=await Promise.all([call(f,checkoutBody()),call(f,checkoutBody({request_id:REQUEST2}))]);
  assert.equal(f.actualSessions,1);assert.deepEqual(responses.map(r=>r.status).sort(),[200,409]);
});
test('reload can resume own pending request',async()=>{
  const f=fixture();await call(f,checkoutBody());const r=await call(f,{action:'status',org_id:ORG});assert.equal(r.body.checkout_request_id,REQUEST);
});
test('completed request never starts another subscription',async()=>{
  const f=fixture();await call(f,checkoutBody());const s=[...f.sessions.values()][0];s.status='complete';s.subscription='sub_fixture';s.customer='cus_fixture';
  const r=await call(f,checkoutBody());assert.equal(r.body.status,'processing');assert.equal(f.actualSessions,1);
});
test('untrusted origin and signature denied before mutation',async()=>{
  const f=fixture();const r=await f.customer(request(checkoutBody(),{origin:'https://evil.invalid'}));assert.equal(r.status,403);
  assert.equal((await webhook(f,event(),'bad')).status,400);assert.equal(f.events.size,0);
});
test('paid+active signed current subscription activates, duplicate webhook idempotent',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);
  assert.equal((await webhook(f)).status,200);const b=f.accounts.get(ORG);assert.equal(b.membership_active,true);const version=b.version;
  assert.equal((await webhook(f)).status,200);assert.equal(b.version,version);assert.equal(f.events.size,1);
});
test('failed payment or incomplete subscription never activates',async()=>{
  for(const [status,invoice] of [['incomplete','paid'],['past_due','open'],['active','open']]) {
    const f=fixture();await call(f,checkoutBody());setSubscription(f,status,invoice);await webhook(f);assert.equal(f.accounts.get(ORG).membership_active,false);
  }
});
test('return URL and checkout complete alone do not grant paid membership',async()=>{
  const f=fixture();await call(f,checkoutBody());assert.equal((await call(f,{action:'status',org_id:ORG})).body.membership_active,false);
  setSubscription(f,'incomplete','open');const s=[...f.sessions.values()][0];Object.assign(s,{status:'complete',subscription:'sub_fixture',customer:'cus_fixture'});
  await webhook(f,event('checkout.session.completed'));assert.equal(f.accounts.get(ORG).membership_active,false);
});
test('old paid invoice outside current service period does not activate',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);f.subscription.latest_invoice.lines.data[0].period.end-=86400;
  await webhook(f);assert.equal(f.accounts.get(ORG).membership_active,false);
});
test('older event reads current Stripe subscription, cannot undo cancellation',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);
  f.subscription.status='canceled';await webhook(f,event('customer.subscription.deleted','evt_cancel'));
  await webhook(f,event('invoice.paid','evt_old_paid'));
  assert.equal(f.accounts.get(ORG).subscription_status,'canceled');assert.equal(f.accounts.get(ORG).membership_active,false);
});
test('CAS conflict re-fetches current state instead of applying stale snapshot',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);
  f.onApply=async()=>{f.accounts.get(ORG).version++;f.subscription.status='canceled';};
  assert.equal((await webhook(f)).status,200);assert.equal(f.accounts.get(ORG).subscription_status,'canceled');assert.ok(f.getSubscriptionCalls>=4);
});
test('webhook before API session save attaches existing attempt and preserves active state',async()=>{
  const f=fixture();f.beforeCreateSave=async s=>{Object.assign(s,{status:'complete',subscription:'sub_fixture',customer:'cus_fixture'});setSubscription(f);assert.equal((await webhook(f,event('customer.subscription.created'))).status,200);};
  const r=await call(f,checkoutBody());assert.equal(r.status,200);assert.equal(f.accounts.get(ORG).membership_active,true);assert.equal(f.attempts.get(REQUEST).status,'complete');
});
test('invoice tax, price, product, customer and metadata mismatches rejected',async()=>{
  for(const mutate of [s=>s.items.data[0].price.unit_amount=1,s=>s.items.data[0].price.product='wrong',s=>s.metadata.org_id=OTHER,s=>s.latest_invoice.total_taxes=[{amount:100}],s=>s.latest_invoice.customer='cus_wrong']){
    const f=fixture();await call(f,checkoutBody());setSubscription(f);mutate(f.subscription);assert.equal((await webhook(f)).status,409);assert.equal(f.events.size,0);
  }
});
test('wrong webhook environment rejected',async()=>{
  const f=fixture();assert.equal((await webhook(f,{...event(),livemode:true})).status,400);assert.equal(f.events.size,0);
});
test('billing portal uses stored own customer, durable idempotent operation',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);
  const r=await call(f,{action:'portal',org_id:ORG,request_id:REQUEST2});assert.equal(r.status,200);assert.match(r.body.url,/^https:\/\/billing.stripe.com\//);
  const r2=await call(f,{action:'portal',org_id:ORG,request_id:REQUEST2});assert.deepEqual(r2,r);
  const returnUrl=new URL(f.portalOperations.get(REQUEST2).params.return_url);assert.equal(returnUrl.origin,PORTAL_ORIGIN);assert.equal(returnUrl.pathname,'/');assert.equal(returnUrl.hash,'');assert.deepEqual([...returnUrl.searchParams],[['customer','1'],['billing','return'],['billing_org',ORG]]);
  assert.equal((await call(f,{action:'portal',org_id:OTHER,request_id:REQUEST2})).status,403);
});
test('expired pending attempt is not offered for resume',async()=>{
  const f=fixture();await call(f,checkoutBody());const s=[...f.sessions.values()][0];s.status='expired';
  await call(f,checkoutBody());const r=await call(f,{action:'status',org_id:ORG});assert.equal(r.body.checkout_request_id,null);assert.equal(r.body.checkout_monthly_pence,null);
});
test('pending status reports immutable amount and terms after draft changes',async()=>{
  const f=fixture();await call(f,checkoutBody());f.selections.calls=10;
  const r=await call(f,{action:'status',org_id:ORG});assert.equal(r.body.monthly_pence,11900);assert.equal(r.body.checkout_monthly_pence,9400);assert.equal(r.body.checkout_terms_version,'fixture-v1');
});
test('replay checks original attempt environment before Stripe call',async()=>{
  const f=fixture();f.loseSessionResponse=true;await call(f,checkoutBody());f.attempts.get(REQUEST).account_id='acct_changed';
  const r=await call(f,checkoutBody());assert.equal(r.status,409);assert.equal(f.stripeCreateCalls.length,1);
});
test('billing management and webhook remain usable while new checkout disabled',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);f.config.enabled=false;
  const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.body.enabled,false);assert.equal(s.body.can_manage_billing,true);
  assert.equal((await call(f,{action:'portal',org_id:ORG,request_id:REQUEST2})).status,200);
  f.deps.stripe.account=async()=>({id:'acct_example',charges_enabled:false});f.subscription.status='canceled';
  assert.equal((await webhook(f,event('customer.subscription.deleted','evt_disabled'))).status,200);assert.equal(f.accounts.get(ORG).membership_active,false);
});
test('billing portal rejects unsafe subscription-changing configuration',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);
  f.portalConfigOverride={features:{subscription_update:{enabled:true},subscription_cancel:{enabled:false}}};
  assert.equal((await call(f,{action:'portal',org_id:ORG,request_id:REQUEST2})).status,503);
});
test('old portal result returns expiry, never a dead link or an implicit new operation',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);
  await call(f,{action:'portal',org_id:ORG,request_id:REQUEST2});f.now+=6*60000;
  const r=await call(f,{action:'portal',org_id:ORG,request_id:REQUEST2});assert.equal(r.status,409);assert.equal(r.body.error,'portal_expired');assert.equal(f.portalOperations.size,1);
});
test('complete checkout awaiting webhook exposes processing and blocks a new checkout',async()=>{
  const f=fixture();await call(f,checkoutBody());Object.assign([...f.sessions.values()][0],{status:'complete',subscription:'sub_fixture',customer:'cus_fixture'});
  await call(f,checkoutBody());const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.body.checkout_status,'processing');assert.equal(s.body.eligible,false);assert.equal(s.body.checkout_request_id,null);assert.equal(s.body.checkout_monthly_pence,9400);
});
test('unknown old result exposes reconciliation state instead of a retry loop',async()=>{
  const f=fixture();f.loseSessionResponse=true;await call(f,checkoutBody());f.now+=24*3600000;
  const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.body.checkout_status,'reconciliation_required');assert.equal(s.body.eligible,false);assert.equal(s.body.checkout_request_id,null);
});
test('invalid or unavailable editable draft never hides existing billing management',async()=>{
  for(const corrupt of [f=>f.selections.rows=[['invalid']],f=>f.deps.readQuote=async()=>{throw Error('Network failure');}]){
    const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);corrupt(f);
    const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.status,200);assert.equal(s.body.membership_active,true);assert.equal(s.body.can_manage_billing,true);assert.equal(s.body.eligible,false);assert.equal(s.body.subscription_monthly_pence,9400);assert.equal(s.body.monthly_pence,null);assert.ok(s.body.reasons.includes('estimate_unavailable'));
  }
});
test('new invalid draft status is informative while payment remains blocked',async()=>{
  const f=fixture();f.selections.rows=[['invalid']];const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.status,200);assert.equal(s.body.eligible,false);assert.ok(s.body.reasons.includes('estimate_unavailable'));assert.equal((await call(f,checkoutBody())).status,422);
});
test('subscribed £94 stays authoritative when editable draft becomes £109.84',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);
  f.selections={...selection(),rows:[[1,0,0,0],[0,0,1,0],[0,0,0,1],[0,0,0,1]],calls:10};
  const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.status,200);assert.equal(s.body.membership_active,true);assert.equal(s.body.subscription_monthly_pence,9400);assert.equal(s.body.monthly_pence,10984);
});
test('subscribed price is not inferred from a different subscription/account attempt',async()=>{
  for(const corrupt of [a=>a.stripe_subscription_id='sub_unrelated',a=>a.account_id='acct_unrelated',a=>a.livemode=true]) {
    const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);corrupt(f.attempts.get(REQUEST));
    const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.status,200);assert.equal(s.body.subscription_monthly_pence,null);
  }
});
