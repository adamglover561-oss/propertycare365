import test from 'node:test';
import assert from 'node:assert/strict';
import {customerHandler,webhookHandler,quote,configured,APP,PORTAL_ORIGIN,PRODUCTION_PROJECT_URL,SANDBOX_PROJECT_URL,SANDBOX_PORTAL_ORIGIN,SANDBOX_PORTAL_PATH,SANDBOX_TERMS_URL,PublicError} from '../shared/core.mjs';

const ORG='10000000-0000-4000-8000-000000000001', OTHER='10000000-0000-4000-8000-000000000002';
const REQUEST='20000000-0000-4000-8000-000000000001', REQUEST2='20000000-0000-4000-8000-000000000002';
const USER='30000000-0000-4000-8000-000000000001';
const clone=x=>structuredClone(x);
const selection=()=>({v:1,plan:'custom',rows:[[6,0,0,0]],calls:5,service:true,grouped:false,review:false});
const config=()=>({projectUrl:PRODUCTION_PROJECT_URL,sandboxBootstrap:false,enabled:true,sandboxVerified:true,taxMode:'none',accountId:'acct_example',livemode:true,secretKey:'sk_live_MOCK_ONLY',webhookSecret:'whsec_MOCK_ONLY',productId:'pc360_commercial_membership',portalConfiguration:'bpc_example',termsVersion:'fixture-v1',termsUrl:'https://propertycare360-commercial-website.onrender.com/terms.html'});
function fixture() {
  const f={now:Date.now(),stripeMode:true,selections:selection(),manager:true,verified:true,authenticated:true,attempts:new Map(),accounts:new Map(),sessions:new Map(),events:new Set(),portalOperations:new Map(),stripeCreateCalls:[],actualSessions:0,subscription:null,getSubscriptionCalls:0,loseSessionResponse:false,failAttach:false,beforeCreateSave:null,onApply:null};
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
      if(billing?.active_attempt_id && f.attempts.get(billing.active_attempt_id)?.status!=='expired') throw new PublicError(409,'checkout_in_progress','Checkout already in progress.');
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
      product:async()=>({id:'pc360_commercial_membership',livemode:f.stripeMode,active:true,metadata:{app:APP}}),
      createSession:async(params,opts)=>{
        f.stripeCreateCalls.push({params:clone(params),opts:clone(opts)});
        assert.ok(f.attempts.has(params.metadata.attempt_id),'durable attempt precedes Stripe call');
        const key=opts.idempotencyKey;
        let s=f.sessions.get(key);
        if(!s){f.actualSessions++;s={id:'cs_test_fixture',status:'open',livemode:f.stripeMode,mode:'subscription',currency:'gbp',amount_total:params.line_items[0].price_data.unit_amount,metadata:clone(params.metadata),client_reference_id:params.client_reference_id,url:'https://checkout.stripe.com/c/pay/cs_test_fixture',customer:null,subscription:null,total_details:{amount_tax:0,amount_discount:0}};f.sessions.set(key,s);}
        if(f.beforeCreateSave){const cb=f.beforeCreateSave;f.beforeCreateSave=null;await cb(s);}
        if(f.loseSessionResponse){f.loseSessionResponse=false;throw Error('Stripe timeout');}
        return clone(s);
      },
      getSession:async sessionId=>clone([...f.sessions.values()].find(s=>s.id===sessionId)),
      getSubscription:async()=>{f.getSubscriptionCalls++;return clone(f.subscription);},
      getInvoice:async()=>clone(f.subscription?.latest_invoice),
      createPortal:async(params,opts)=>{assert.equal(params.customer,'cus_fixture');assert.equal(opts.idempotencyKey,'pc360-portal-'+REQUEST2);return {url:'https://billing.stripe.com/p/session/example'};},
      portalConfiguration:async()=>({id:'bpc_example',livemode:f.stripeMode,active:true,features:{subscription_update:{enabled:false},subscription_cancel:{enabled:false}},...f.portalConfigOverride}),
      verifyEvent:async(raw,signature)=>{if(signature!=='fixture-valid')throw Error('Bad signature');return JSON.parse(raw);},
    }
  };
  f.deps=deps;f.config=config();f.customer=customerHandler(deps,f.config);f.webhook=webhookHandler(deps,f.config);
  return f;
}
function request(body,headers={}) {return new Request('https://example.invalid/billing',{method:'POST',headers:{authorization:'Bearer mock',origin:PORTAL_ORIGIN,'content-type':'application/json',...headers},body:JSON.stringify(body)});}
function sandboxFixture() {
  const f=fixture();
  Object.assign(f.config,{projectUrl:SANDBOX_PROJECT_URL,sandboxBootstrap:true,sandboxVerified:false,livemode:false,secretKey:'sk_test_MOCK_ONLY',termsUrl:SANDBOX_TERMS_URL});
  f.stripeMode=false;
  f.origin=SANDBOX_PORTAL_ORIGIN;
  return f;
}
const checkoutBody=(extra={})=>({action:'checkout',org_id:ORG,request_id:REQUEST,accepted_terms_version:'fixture-v1',...extra});
async function call(f,body){const r=await f.customer(request(body,{origin:f.origin||PORTAL_ORIGIN}));return {status:r.status,body:await r.json()};}
function event(type='invoice.paid',eventId='evt_fixture',livemode=true){return {id:eventId,type,livemode,data:{object:{id:type.startsWith('checkout.')?'cs_test_fixture':type.startsWith('invoice.')?'in_fixture':'sub_fixture'}}};}
async function webhook(f,e=event('invoice.paid','evt_fixture',f.stripeMode),signature='fixture-valid'){const r=await f.webhook(new Request('https://example.invalid/webhook',{method:'POST',headers:{'stripe-signature':signature},body:JSON.stringify(e)}));return {status:r.status,body:await r.json()};}
function setSubscription(f,status='active',invoiceStatus='paid') {
  const a=f.attempts.get(REQUEST),start=Math.floor(f.now/1000),end=start+30*86400;
  f.subscription={id:'sub_fixture',livemode:f.stripeMode,status,customer:'cus_fixture',metadata:clone(a.params.metadata),cancel_at_period_end:false,automatic_tax:{enabled:false},discounts:[],default_tax_rates:[],items:{data:[{id:'si_fixture',quantity:1,current_period_start:start,current_period_end:end,tax_rates:[],price:{id:'price_fixture',unit_amount:a.monthly_pence,currency:'gbp',product:a.product_id,recurring:{interval:'month',interval_count:1}}}]},latest_invoice:{id:'in_fixture',livemode:f.stripeMode,status:invoiceStatus,customer:'cus_fixture',currency:'gbp',total:a.monthly_pence,amount_paid:invoiceStatus==='paid'?a.monthly_pence:0,amount_remaining:invoiceStatus==='paid'?0:a.monthly_pence,total_taxes:[],total_discount_amounts:[],parent:{subscription_details:{subscription:'sub_fixture'}},lines:{has_more:false,data:[{amount:a.monthly_pence,parent:{subscription_item_details:{subscription_item:'si_fixture'}},period:{start,end}}]}}};
}
function observeCalls(target,names) {
  const calls=[];
  for(const name of names) {
    const original=target[name];
    target[name]=async(...args)=>{calls.push(name);return original(...args);};
  }
  return calls;
}
const DATABASE_METHODS=['authenticate','isManager','readQuote','billing','attempt','claimCheckout','attachSession','markExpired','applyEvent','claimPortal','savePortal'];
async function checkoutWebhookFixture() {
  const f=fixture();await call(f,checkoutBody());setSubscription(f);
  // Stripe completed checkout before the API response saved its session ID.
  f.attempts.get(REQUEST).stripe_session_id=null;
  const session=[...f.sessions.values()][0];
  Object.assign(session,{status:'complete',customer:'cus_fixture',subscription:'sub_fixture'});
  return {f,session};
}
test('mixed appliances and six-boiler portfolio use the small business fee',()=>{
  assert.equal(quote({...selection(),rows:[[1,0,0,0],[0,0,1,0],[0,0,0,1],[0,0,0,1]],calls:10}).monthly_pence,9583);
  assert.equal(quote(selection()).monthly_pence,7999);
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
test('explicit isolated sandbox bootstrap starts test checkout without claiming verification',async()=>{
  for(const key of ['sk_test_MOCK_ONLY','rk_test_MOCK_ONLY']) {
    const f=sandboxFixture();f.config.secretKey=key;
    const status=await call(f,{action:'status',org_id:ORG});
    assert.equal(status.body.enabled,true);assert.equal(status.body.eligible,true);assert.equal(status.body.membership_active,false);
    assert.equal((await call(f,checkoutBody())).status,200);
    assert.equal(f.stripeCreateCalls[0].params.line_items[0].price_data.unit_amount,7999);
    assert.equal(f.attempts.get(REQUEST).livemode,false);assert.equal(f.config.sandboxVerified,false);
    assert.equal((await call(f,{action:'status',org_id:ORG})).body.membership_active,false);
  }
});
test('live checkout still requires sandbox proof and cannot use the bootstrap flag',async()=>{
  for(const bootstrap of [false,true]) {
    const f=fixture();Object.assign(f.config,{livemode:true,secretKey:'sk_live_MOCK_ONLY',sandboxVerified:false,sandboxBootstrap:bootstrap});
    assert.equal(configured(f.config),false);
    assert.equal((await call(f,checkoutBody())).status,503);assert.equal(f.attempts.size,0);assert.equal(f.actualSessions,0);
  }
  const c={...config(),livemode:true,secretKey:'rk_live_MOCK_ONLY'};
  assert.equal(configured(c),true,'all existing live prerequisites remain necessary');
  c.sandboxBootstrap=true;assert.equal(configured(c),false,'production rejects a misplaced bootstrap flag even with proof');
});
test('verified production checkout retains its live provider checks and fixed return origin',async()=>{
  const f=fixture();Object.assign(f.config,{livemode:true,secretKey:'rk_live_MOCK_ONLY'});
  f.deps.stripe.product=async()=>({id:f.config.productId,livemode:true,active:true,metadata:{app:APP}});
  f.beforeCreateSave=async session=>{session.livemode=true;};
  assert.equal((await call(f,checkoutBody())).status,200);
  assert.equal(f.attempts.get(REQUEST).livemode,true);assert.equal(f.actualSessions,1);
  const url=new URL(f.stripeCreateCalls[0].params.success_url);
  assert.equal(url.origin,PORTAL_ORIGIN);assert.equal(url.pathname,'/');
  assert.equal(f.config.sandboxBootstrap,false);assert.equal(f.config.sandboxVerified,true);
});
test('production test or missing keys block every provider operation while readiness and preflight remain readable',async()=>{
  for(const change of [{livemode:false,secretKey:'sk_test_MOCK_ONLY'},{livemode:false,secretKey:'rk_test_MOCK_ONLY'},{livemode:true,secretKey:'sk_test_MOCK_ONLY'},{livemode:false,secretKey:'sk_live_MOCK_ONLY'},{livemode:null,secretKey:''}]) {
    const f=fixture();Object.assign(f.config,change);f.countsMatch=false;
    const providerCalls=observeCalls(f.deps.stripe,Object.keys(f.deps.stripe));
    const preflight=await f.customer(new Request('https://example.invalid/billing',{method:'OPTIONS',headers:{origin:PORTAL_ORIGIN}}));
    assert.equal(preflight.status,200);assert.equal(preflight.headers.get('access-control-allow-origin'),PORTAL_ORIGIN);
    const status=await call(f,{action:'status',org_id:ORG});assert.equal(status.status,200);
    assert.equal(status.body.enabled,false);assert.equal(status.body.can_manage_billing,false);assert.equal(status.body.monthly_pence,7999);
    assert.ok(status.body.reasons.includes('checkout_not_enabled'));assert.ok(status.body.reasons.includes('add_matching_properties'));
    assert.equal((await call(f,checkoutBody())).status,503);
    assert.equal((await call(f,{action:'portal',org_id:ORG,request_id:REQUEST2})).status,503);
    assert.equal((await webhook(f)).status,503);
    assert.deepEqual(providerCalls,[]);assert.equal(f.attempts.size,0);assert.equal(f.events.size,0);
  }
});
test('sandbox bootstrap requires the exact runtime project, explicit boolean opt-in and test mode',async()=>{
  const changes=[
    {projectUrl:undefined},{projectUrl:PRODUCTION_PROJECT_URL},{projectUrl:'https://zwehrboymqtmzrqucyyc.supabase.co'},
    {projectUrl:SANDBOX_PROJECT_URL+'/'},{projectUrl:SANDBOX_PROJECT_URL+'.evil.invalid'},
    {projectUrl:SANDBOX_PROJECT_URL.replace('https:','http:')},{projectUrl:SANDBOX_PROJECT_URL+'?project=allowed'},
    {sandboxBootstrap:false},{sandboxBootstrap:undefined},{sandboxBootstrap:'true'},
    {livemode:true},{livemode:null},{secretKey:'sk_live_MOCK_ONLY'},{secretKey:'rk_live_MOCK_ONLY'},{secretKey:'invalid'},
    {accountId:''},{accountId:'invalid'}
  ];
  for(const change of changes) {
    const f=sandboxFixture();Object.assign(f.config,{sandboxVerified:true},change);
    let authCalls=0,verifyCalls=0;
    f.deps.authenticate=async()=>{authCalls++;throw Error('must not authenticate');};
    f.deps.stripe.verifyEvent=async()=>{verifyCalls++;throw Error('must not verify');};
    const r=await call(f,checkoutBody());assert.equal(r.status,503,JSON.stringify(change));assert.equal(r.body.error,'billing_environment_invalid');
    assert.equal((await webhook(f)).status,503);
    assert.equal(authCalls,0);assert.equal(verifyCalls,0);assert.equal(f.actualSessions,0);assert.equal(f.attempts.size,0);assert.equal(f.events.size,0);
  }
});
test('sandbox bootstrap preserves enablement, required configuration and provider ownership gates',async()=>{
  for(const key of ['enabled','webhookSecret','productId','portalConfiguration','termsVersion','termsUrl','taxMode']) {
    const f=sandboxFixture();f.config[key]='';
    assert.equal((await call(f,checkoutBody())).status,503,key);assert.equal(f.attempts.size,0);assert.equal(f.actualSessions,0);
  }
  const wrongAccount=sandboxFixture();wrongAccount.accountOverride='acct_other';
  assert.equal((await call(wrongAccount,checkoutBody())).status,503);assert.equal(wrongAccount.attempts.size,0);
  for(const change of [{livemode:true},{id:'prod_other'},{active:false},{metadata:{app:'domestic'}}]) {
    const f=sandboxFixture();f.deps.stripe.product=async()=>({id:f.config.productId,livemode:false,active:true,metadata:{app:APP},...change});
    assert.equal((await call(f,checkoutBody())).status,503);assert.equal(f.attempts.size,0);assert.equal(f.actualSessions,0);
  }
});
test('sandbox and production CORS admit only their own fixed origin',async()=>{
  for(const f of [fixture(),sandboxFixture()]) {
    const own=f.origin||PORTAL_ORIGIN;
    const good=await f.customer(new Request('https://example.invalid/billing',{method:'OPTIONS',headers:{origin:own}}));
    assert.equal(good.status,200);assert.equal(good.headers.get('access-control-allow-origin'),own);
    for(const origin of [own===PORTAL_ORIGIN?SANDBOX_PORTAL_ORIGIN:PORTAL_ORIGIN,own+'.evil.invalid',own.replace('https:','http:'),own+':8443','https://evil.invalid','null']) {
      const preflight=await f.customer(new Request('https://example.invalid/billing',{method:'OPTIONS',headers:{origin}}));
      const checkout=await f.customer(request(checkoutBody(),{origin}));
      assert.equal(preflight.status,403,origin);assert.equal(preflight.headers.get('access-control-allow-origin'),null);
      assert.equal(checkout.status,403,origin);assert.equal(checkout.headers.get('access-control-allow-origin'),null);
    }
    assert.equal(f.actualSessions,0);assert.equal(f.attempts.size,0);
    const invalid=await f.customer(request({...checkoutBody(),amount:1},{origin:own}));
    assert.equal(invalid.status,400);assert.equal(invalid.headers.get('access-control-allow-origin'),own);
  }
});
test('sandbox terms are confined to the exact test page and never trusted by production',async()=>{
  const live=fixture();live.config.termsUrl=SANDBOX_TERMS_URL;
  assert.equal((await call(live,checkoutBody())).status,503);
  for(const url of [SANDBOX_PORTAL_ORIGIN+'/terms.html',SANDBOX_TERMS_URL+'?override=1',SANDBOX_TERMS_URL+'#other',SANDBOX_TERMS_URL.replace('https:','http:'),SANDBOX_TERMS_URL.replace('.onrender.com','.onrender.com.evil.invalid'),SANDBOX_TERMS_URL.replace('https://','https://user:pass@')]) {
    const f=sandboxFixture();f.config.termsUrl=url;
    assert.equal((await call(f,checkoutBody())).status,503,url);assert.equal(f.actualSessions,0);
  }
});
test('sandbox checkout and billing portal return to the fixed staging path and authorized business',async()=>{
  const f=sandboxFixture();await call(f,checkoutBody());
  const params=f.stripeCreateCalls[0].params;
  for(const [field,state] of [['success_url','success'],['cancel_url','cancelled']]) {
    const u=new URL(params[field]);assert.equal(u.origin,SANDBOX_PORTAL_ORIGIN);assert.equal(u.pathname,SANDBOX_PORTAL_PATH);assert.equal(u.hash,'');
    assert.deepEqual([...u.searchParams],[['customer','1'],['billing',state],['billing_org',ORG]]);
  }
  setSubscription(f);assert.equal((await webhook(f)).status,200);f.config.enabled=false;
  assert.equal((await call(f,{action:'portal',org_id:ORG,request_id:REQUEST2})).status,200);
  const u=new URL(f.portalOperations.get(REQUEST2).params.return_url);
  assert.equal(u.origin,SANDBOX_PORTAL_ORIGIN);assert.equal(u.pathname,SANDBOX_PORTAL_PATH);
  assert.deepEqual([...u.searchParams],[['customer','1'],['billing','return'],['billing_org',ORG]]);
  assert.equal(f.config.sandboxVerified,false);
});
test('sandbox callers cannot override project, environment, origins or returns',async()=>{
  for(const extra of [{projectUrl:PRODUCTION_PROJECT_URL},{sandboxBootstrap:true},{livemode:true},{portalOrigin:PORTAL_ORIGIN},{return_url:PORTAL_ORIGIN}]) {
    const f=sandboxFixture();assert.equal((await call(f,checkoutBody(extra))).status,400);assert.equal(f.actualSessions,0);assert.equal(f.attempts.size,0);
  }
});
test('sandbox activation still requires a valid signed event and current paid matching subscription',async()=>{
  const f=sandboxFixture();await call(f,checkoutBody());setSubscription(f,'active','open');
  assert.equal((await webhook(f,event(),'bad')).status,400);assert.equal(f.events.size,0);
  assert.equal((await webhook(f,{...event(),livemode:true})).status,400);assert.equal(f.events.size,0);
  assert.equal((await webhook(f,{...event('invoice.paid','evt_fixture',false),account:'acct_other'})).status,400);assert.equal(f.events.size,0);
  assert.equal((await webhook(f)).status,200);assert.equal(f.accounts.get(ORG).membership_active,false);
  setSubscription(f);assert.equal((await webhook(f,event('invoice.paid','evt_paid_sandbox',false))).status,200);
  assert.equal(f.accounts.get(ORG).membership_active,true);assert.equal(f.config.sandboxVerified,false);
  const version=f.accounts.get(ORG).version;
  assert.equal((await webhook(f,event('invoice.paid','evt_paid_sandbox',false))).status,200);assert.equal(f.accounts.get(ORG).version,version);
});
test('wrong account or live/test key mismatch fails closed',async()=>{
  const f=fixture();f.accountOverride='acct_wrong';assert.equal((await call(f,checkoutBody())).status,503);
  const g=fixture();g.config.livemode=false;assert.equal((await call(g,checkoutBody())).status,503);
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
  const r=await call(f,checkoutBody());assert.equal(r.status,200);assert.equal(r.body.monthly_pence,7999);
  const p=f.stripeCreateCalls[0].params;assert.equal(p.mode,'subscription');assert.equal(p.ui_mode,'hosted_page');assert.deepEqual(p.automatic_tax,{enabled:false});assert.deepEqual(p.subscription_data.default_tax_rates,[]);assert.equal(p.line_items[0].price_data.unit_amount,7999);assert.equal(p.allow_promotion_codes,false);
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
  const r=await call(f,checkoutBody());assert.equal(r.status,200);assert.equal(r.body.monthly_pence,7999);assert.equal(f.actualSessions,1);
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
test('ordinary Domestic checkout, invoice and subscription events are acknowledged without any database call',async()=>{
  for(const app of [undefined,'pc360_domestic']) for(const type of ['checkout.session.completed','invoice.paid','customer.subscription.updated']) {
    const f=fixture();const metadata=app?{app}:{};
    f.deps.stripe.getSession=async()=>({id:'cs_domestic',metadata});
    f.deps.stripe.getSubscription=async()=>({id:'sub_domestic',metadata});
    f.deps.stripe.getInvoice=async()=>({parent:{subscription_details:{subscription:'sub_domestic'}}});
    const databaseCalls=observeCalls(f.deps,DATABASE_METHODS);
    const r=await webhook(f,event(type));assert.equal(r.status,200);assert.equal(r.body.ignored,true);assert.deepEqual(databaseCalls,[]);
  }
});
test('missing or malformed Commercial attempt metadata is acknowledged only after signature and environment validation',async()=>{
  for(const attemptId of [undefined,null,'','not-a-uuid','00000000-0000-0000-0000-000000000000',42,[REQUEST]]) for(const type of ['checkout.session.completed','invoice.paid','customer.subscription.updated']) {
    const f=fixture();const metadata={app:APP,attempt_id:attemptId};
    f.deps.stripe.getSession=async()=>({id:'cs_fixture',metadata});
    f.deps.stripe.getSubscription=async()=>({id:'sub_fixture',metadata});
    f.deps.stripe.getInvoice=async()=>({parent:{subscription_details:{subscription:'sub_fixture'}}});
    const databaseCalls=observeCalls(f.deps,DATABASE_METHODS);
    const r=await webhook(f,event(type));assert.equal(r.status,200);assert.equal(r.body.ignored,true);assert.deepEqual(databaseCalls,[]);
    assert.equal((await webhook(f,event(type),'bad')).status,400);
    assert.equal((await webhook(f,event(type,'evt_wrong_mode',false))).status,400);assert.deepEqual(databaseCalls,[]);
  }
});
test('metadata that becomes malformed on the current subscription read is ignored without writes',async()=>{
  const {f}=await checkoutWebhookFixture();const get=f.deps.stripe.getSubscription;let reads=0;
  f.deps.stripe.getSubscription=async subId=>{const result=await get(subId);if(++reads===2)delete result.metadata.attempt_id;return result;};
  const writes=observeCalls(f.deps,['attachSession','applyEvent','markExpired']);
  const r=await webhook(f,event('checkout.session.completed'));assert.equal(r.status,200);assert.equal(r.body.ignored,true);
  assert.deepEqual(writes,[]);assert.equal(f.events.size,0);
});
test('syntactically valid unknown attempt references remain retryable and never mutate billing',async()=>{
  for(const type of ['checkout.session.completed','invoice.paid','customer.subscription.updated']) {
    const f=fixture();const metadata={app:APP,attempt_id:REQUEST};
    f.deps.stripe.getSession=async()=>({id:'cs_fixture',metadata});
    f.deps.stripe.getSubscription=async()=>({id:'sub_fixture',metadata});
    f.deps.stripe.getInvoice=async()=>({parent:{subscription_details:{subscription:'sub_fixture'}}});
    const databaseCalls=observeCalls(f.deps,DATABASE_METHODS);
    const r=await webhook(f,event(type));assert.equal(r.status,503);assert.equal(r.body.error,'record_not_ready');
    assert.deepEqual(databaseCalls,['attempt']);assert.equal(f.events.size,0);
  }
});
test('checkout webhook rejects mismatched product, org, attempt, customer, subscription and amount before every write',async()=>{
  const mismatches=[
    ['product',({f})=>{f.subscription.items.data[0].price.product='prod_domestic';}],
    ['subscription org',({f})=>{f.subscription.metadata.org_id=OTHER;}],
    ['subscription attempt',({f})=>{f.subscription.metadata.attempt_id=REQUEST2;}],
    ['session attempt',({session})=>{session.metadata.attempt_id=REQUEST2;session.client_reference_id=REQUEST2;}],
    ['session customer with no stored customer',({session})=>{session.customer='cus_domestic';}],
    ['existing billing customer',({f})=>{f.accounts.get(ORG).stripe_customer_id='cus_domestic';}],
    ['subscription reference',({f})=>{f.subscription.id='sub_domestic';}],
    ['subscription amount',({f})=>{f.subscription.items.data[0].price.unit_amount=1;}],
    ['invoice amount',({f})=>{f.subscription.latest_invoice.total=1;}],
    ['metadata amount',({f})=>{f.subscription.metadata.monthly_pence='1';}],
    ['session amount',({session})=>{session.amount_total=1;}],
  ];
  for(const [name,mutate] of mismatches) {
    const context=await checkoutWebhookFixture(),{f}=context;
    const other=clone(f.attempts.get(REQUEST));other.id=REQUEST2;other.params.metadata.attempt_id=REQUEST2;
    f.attempts.set(REQUEST2,other);mutate(context);
    const before=clone({attempts:[...f.attempts],accounts:[...f.accounts]});
    const writes=observeCalls(f.deps,['attachSession','applyEvent','markExpired']);
    const r=await webhook(f,event('checkout.session.completed'));
    assert.equal(r.status,409,name);assert.equal(r.body.error,'billing_mismatch',name);assert.deepEqual(writes,[],name);
    assert.deepEqual({attempts:[...f.attempts],accounts:[...f.accounts]},before,name);assert.equal(f.events.size,0,name);
  }
});
test('valid checkout webhook applies the validated snapshot before linking a missing session and duplicates do not write again',async()=>{
  const {f}=await checkoutWebhookFixture();const writes=observeCalls(f.deps,['attachSession','applyEvent']);
  assert.equal((await webhook(f,event('checkout.session.completed'))).status,200);
  assert.deepEqual(writes,['applyEvent','attachSession']);
  assert.equal(f.attempts.get(REQUEST).stripe_session_id,'cs_test_fixture');assert.equal(f.accounts.get(ORG).membership_active,true);
  const version=f.accounts.get(ORG).version;writes.length=0;
  assert.equal((await webhook(f,event('checkout.session.completed'))).status,200);
  assert.deepEqual(writes,['applyEvent']);assert.equal(f.accounts.get(ORG).version,version);assert.equal(f.events.size,1);
});
test('checkout webhook retries finish session attachment after committed apply or attachment response failures',async()=>{
  for(const failure of ['apply response','attachment']) {
    const {f}=await checkoutWebhookFixture();
    if(failure==='attachment') f.failAttach=true;
    else {
      const apply=f.deps.applyEvent;let loseResponse=true;
      f.deps.applyEvent=async e=>{const result=await apply(e);if(loseResponse){loseResponse=false;throw Error('DB response lost');}return result;};
    }
    assert.equal((await webhook(f,event('checkout.session.completed'))).status,503,failure);
    assert.equal(f.accounts.get(ORG).membership_active,true);assert.equal(f.events.size,1);assert.equal(f.attempts.get(REQUEST).stripe_session_id,null);
    assert.equal((await webhook(f,event('checkout.session.completed'))).status,200,failure);
    assert.equal(f.attempts.get(REQUEST).stripe_session_id,'cs_test_fixture');assert.equal(f.events.size,1);assert.equal(f.actualSessions,1);
  }
});
test('checkout CAS conflict re-reads Stripe before attachment and cannot restore stale active membership',async()=>{
  const {f}=await checkoutWebhookFixture();const writes=observeCalls(f.deps,['attachSession','applyEvent']);
  f.onApply=async()=>{f.accounts.get(ORG).version++;f.subscription.status='canceled';};
  assert.equal((await webhook(f,event('checkout.session.completed'))).status,200);
  assert.deepEqual(writes,['applyEvent','applyEvent','attachSession']);assert.ok(f.getSubscriptionCalls>=4);
  assert.equal(f.accounts.get(ORG).subscription_status,'canceled');assert.equal(f.accounts.get(ORG).membership_active,false);
});
test('provider and database lookup failures stay retryable without session attachment',async()=>{
  for(const failure of ['provider','database']) {
    const {f}=await checkoutWebhookFixture();
    if(failure==='provider') f.deps.stripe.getSubscription=async()=>{throw Error('Provider unavailable');};
    else f.deps.attempt=async()=>{throw Error('Database unavailable');};
    const writes=observeCalls(f.deps,['attachSession','applyEvent','markExpired']);
    const r=await webhook(f,event('checkout.session.completed'));assert.equal(r.status,503);assert.equal(r.body.error,'temporarily_unavailable');
    assert.deepEqual(writes,[]);assert.equal(f.events.size,0);
  }
});
test('expired no-subscription checkout still records expiry without activation',async()=>{
  const f=fixture();await call(f,checkoutBody());const session=[...f.sessions.values()][0];session.status='expired';
  assert.equal((await webhook(f,event('checkout.session.expired'))).status,200);
  assert.equal(f.attempts.get(REQUEST).status,'expired');assert.equal((await call(f,{action:'status',org_id:ORG})).body.membership_active,false);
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
  const f=fixture();assert.equal((await webhook(f,{...event(),livemode:false})).status,400);assert.equal(f.events.size,0);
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
  const r=await call(f,{action:'status',org_id:ORG});assert.equal(r.body.monthly_pence,10499);assert.equal(r.body.checkout_monthly_pence,7999);assert.equal(r.body.checkout_terms_version,'fixture-v1');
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
  await call(f,checkoutBody());const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.body.checkout_status,'processing');assert.equal(s.body.eligible,false);assert.equal(s.body.checkout_request_id,null);assert.equal(s.body.checkout_monthly_pence,7999);
});
test('unknown old result exposes reconciliation state instead of a retry loop',async()=>{
  const f=fixture();f.loseSessionResponse=true;await call(f,checkoutBody());f.now+=24*3600000;
  const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.body.checkout_status,'reconciliation_required');assert.equal(s.body.eligible,false);assert.equal(s.body.checkout_request_id,null);
});
test('invalid or unavailable editable draft never hides existing billing management',async()=>{
  for(const corrupt of [f=>f.selections.rows=[['invalid']],f=>f.deps.readQuote=async()=>{throw Error('Network failure');}]){
    const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);corrupt(f);
    const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.status,200);assert.equal(s.body.membership_active,true);assert.equal(s.body.can_manage_billing,true);assert.equal(s.body.eligible,false);assert.equal(s.body.subscription_monthly_pence,7999);assert.equal(s.body.monthly_pence,null);assert.ok(s.body.reasons.includes('estimate_unavailable'));
  }
});
test('new invalid draft status is informative while payment remains blocked',async()=>{
  const f=fixture();f.selections.rows=[['invalid']];const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.status,200);assert.equal(s.body.eligible,false);assert.ok(s.body.reasons.includes('estimate_unavailable'));assert.equal((await call(f,checkoutBody())).status,422);
});
test('subscribed £79.99 stays authoritative when editable draft becomes £95.83',async()=>{
  const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);
  f.selections={...selection(),rows:[[1,0,0,0],[0,0,1,0],[0,0,0,1],[0,0,0,1]],calls:10};
  const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.status,200);assert.equal(s.body.membership_active,true);assert.equal(s.body.subscription_monthly_pence,7999);assert.equal(s.body.monthly_pence,9583);
});
test('subscribed price is not inferred from a different subscription/account attempt',async()=>{
  for(const corrupt of [a=>a.stripe_subscription_id='sub_unrelated',a=>a.account_id='acct_unrelated',a=>a.livemode=false]) {
    const f=fixture();await call(f,checkoutBody());setSubscription(f);await webhook(f);corrupt(f.attempts.get(REQUEST));
    const s=await call(f,{action:'status',org_id:ORG});assert.equal(s.status,200);assert.equal(s.body.subscription_monthly_pence,null);
  }
});

test('an empty servicing estimate and a small grouped request cannot open checkout',async()=>{
 for(const [qty,grouped,reason] of [[0,false,'add_service_appliances'],[6,true,'discount_approval_required']]){
  const f=fixture();f.selections.rows=[[qty,0,0,0]];f.selections.grouped=grouped;
  const result=await call(f,checkoutBody());assert.equal(result.status,409);assert.ok(result.body.reasons.includes(reason));assert.equal(f.actualSessions,0);
 }
});
test('pay-as-you-go without listed appliances is still a valid choice',async()=>{
 const f=fixture();Object.assign(f.selections,{plan:'essential',calls:0,service:false,rows:[[0,0,0,0]]});
 const result=await call(f,checkoutBody());assert.equal(result.status,200);assert.equal(result.body.monthly_pence,1499);
});

test('software is charged once per portfolio at every size from 1 to 100',()=>{
 const brackets=[[5,1499],[15,2499],[25,2900],[50,4900],[100,7900]];
 for(let n=1;n<=100;n++){
  const [end,top]=brackets.find(([limit])=>n<=limit);
  const fee=top-(end-n)*(n>50?60:n>25?80:0);
  const rows=Array.from({length:n},()=>[0,0,0,0]);
  const data={v:1,plan:'essential',service:false,grouped:false,review:false,calls:0,rows};
  assert.equal(quote(data).monthly_pence,fee);
  data.plan='professional';data.service=true;data.calls=5;data.rows[0][0]=6;
  assert.equal(quote(data).monthly_pence,fee+6500);
 }
});

const closeBody={action:'close_checkout',org_id:ORG,request_id:REQUEST};
async function buildChangedQuote(){
 const f=fixture();
 f.selections={v:1,plan:'custom',rows:[[0,0,0,0]],calls:0,review:false,grouped:false,service:false};
 assert.equal((await call(f,checkoutBody())).body.monthly_pence,1499);
 f.selections={...f.selections,rows:[[1,0,0,0]],calls:4,service:true};
 const session=[...f.sessions.values()][0];session.payment_status='unpaid';
 f.expirations=0;f.session=session;
 f.deps.stripe.expireSession=async(id,opts)=>{
  assert.equal(id,session.id);assert.equal(opts.idempotencyKey,'pc360-close-'+REQUEST);
  f.expirations++;session.status='expired';return clone(session);
 };
 return f;
}
test('unpaid software quote can be closed and replaced by a custom service plan after appliance confirmation',async()=>{
 const f=await buildChangedQuote();f.countsMatch=false;
 const before=(await call(f,{action:'status',org_id:ORG})).body;
 assert.equal(before.can_close_checkout,true);assert.equal(before.checkout_matches_quote,false);
 assert.equal(before.checkout_monthly_pence,1499);assert.equal(before.monthly_pence,4166);
 assert.equal((await call(f,closeBody)).body.status,'expired');
 assert.equal(f.expirations,1);assert.equal(f.attempts.get(REQUEST).status,'expired');
 assert.equal((await call(f,closeBody)).status,409);
 assert.equal((await call(f,checkoutBody({request_id:REQUEST2}))).status,409);
 f.countsMatch=true;
 const ok=await call(f,checkoutBody({request_id:REQUEST2}));assert.equal(ok.status,200);assert.equal(ok.body.monthly_pence,4166);
 assert.equal(f.expirations,1);assert.equal(f.actualSessions,2);
});
test('an equal price with different appliance kinds is a changed quote',async()=>{
 const f=fixture();await call(f,checkoutBody());
 assert.equal((await call(f,{action:'status',org_id:ORG})).body.checkout_matches_quote,true);
 f.selections.rows=[[0,6,0,0]];
 assert.equal((await call(f,{action:'status',org_id:ORG})).body.checkout_matches_quote,false);
});
test('only the initiating manager may expire the active session for the correct business',async()=>{
 for(const change of [f=>f.manager=false,f=>f.verified=false,f=>f.attempts.get(REQUEST).user_id=OTHER,f=>f.attempts.get(REQUEST).org_id=OTHER,f=>f.accounts.get(ORG).active_attempt_id=REQUEST2,f=>f.attempts.get(REQUEST).livemode=false,f=>f.accounts.get(ORG).stripe_account_id='acct_wrong',f=>f.session.metadata.org_id=OTHER,f=>f.session.amount_total=1,f=>f.attempts.get(REQUEST).status='complete']){
  const f=await buildChangedQuote();change(f);
  assert.ok((await call(f,closeBody)).status>=400);assert.equal(f.expirations,0);
 }
});
test('paid, completed or subscription-linked sessions are never closed',async()=>{
 for(const patch of [{status:'complete'},{payment_status:'paid'},{subscription:'sub_example'}]){
  const f=await buildChangedQuote();Object.assign(f.session,patch);
  assert.equal((await call(f,closeBody)).status,409);assert.equal(f.expirations,0);assert.equal(f.attempts.get(REQUEST).status,'open');
 }
});
test('a raced payment or an unverified timeout cannot release the duplicate checkout guard',async()=>{
 for(const status of ['complete','open','expired']){
  const f=await buildChangedQuote();
  f.deps.stripe.expireSession=async()=>{f.session.status=status;throw Error('Timeout')};
  const result=await call(f,closeBody);
  assert.equal(result.status,status==='expired'?200:409);
  assert.equal(f.attempts.get(REQUEST).status,status==='expired'?'expired':'open');
 }
});
