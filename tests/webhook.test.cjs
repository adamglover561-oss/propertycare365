const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const {stripTypeScriptTypes}=require('node:module');
const {webcrypto}=require('node:crypto');
function setup(){
  const tables={properties:[{id:'prop',customer_id:'customer',next_boiler_service_due:null,next_plumbing_check_due:null}],customers:[{id:'customer',stripe_customer_id:'cus_original'}],subscriptions:[],property_cover:[],plans:[{id:'plan',code:'home_care_first_property',monthly_price_pence:4900}],billing_records:[]};
  const reported=[];
  const client={rpc(name,args){return {abortSignal(){reported.push({name,args});return {error:null}}}},from(table){
    let action='select',patch,filters=[],orFilters;
    const q={
      select(){return q;},eq(k,v){filters.push(r=>r[k]===v);return q;},
      is(k,v){filters.push(r=>r[k]===v);return q;},limit(){return q;},
      or(s){orFilters=s.split(',').map(s=>{const [k,op,...v]=s.split('.');return r=>r[k]===v.join('.');});return q;},
      update(v){action='update';patch=v;return q;},insert(v){action='insert';patch=v;return q;},
      upsert(v){action='upsert';patch=v;return q;},
      async maybeSingle(){const r=await q;return {...r,data:r.data?.[0]??null};},
      async single(){return q.maybeSingle();},
      then(resolve,reject){
        let rows=tables[table]??=[];
        let found=rows.filter(r=>filters.every(f=>f(r))&&(!orFilters||orFilters.some(f=>f(r))));
        if(action==='update')found.forEach(r=>Object.assign(r,patch));
        if(action==='insert'||action==='upsert'){
          const old=action==='upsert'?rows.find(r=>patch.stripe_subscription_id?r.stripe_subscription_id===patch.stripe_subscription_id:r.subscription_id===patch.subscription_id&&r.property_id===patch.property_id):null;
          if(old){Object.assign(old,patch);found=[old];}
          else{const row={id:table+'_'+rows.length,...patch};rows.push(row);found=[row];tables[table]=rows;}
        }
        return Promise.resolve({data:found,error:null}).then(resolve,reject);
      }
    };return q;
  }};
  const source=fs.readFileSync('supabase/functions/stripe-webhook/index.ts','utf8').replace(/^import .*;$/m,'');
  const context=vm.createContext({AbortSignal,createClient:()=>client,Deno:{env:{get:k=>k==='SUPABASE_SERVICE_ROLE_KEY'?'local-test-key':k==='SUPABASE_URL'?'https://example.invalid':undefined},serve:()=>{}},console,crypto:webcrypto,TextEncoder,Response,Date});
  vm.runInContext(stripTypeScriptTypes(source),context);
  return {context,tables,reported,client};
}
test('checkout records one invoice and keeps canonical customer across properties',async()=>{
  const {context:c,tables:t}=setup();
  const s={id:'cs_1',client_reference_id:'hc_customer__prop',customer:'cus_new',subscription:'sub_1',invoice:'in_1',payment_status:'paid',amount_total:4900,currency:'gbp'};
  await c.processCheckoutCompleted(s);
  assert.equal(t.customers[0].stripe_customer_id,'cus_original');
  assert.equal(t.property_cover[0].monthly_price_pence,4900);
  await c.processInvoice({id:'in_1',customer:'cus_new',parent:{subscription_details:{subscription:'sub_1'}},amount_paid:4900,currency:'gbp'},true);
  assert.equal(t.billing_records.length,1);
  assert.equal(t.billing_records[0].stripe_invoice_id,'in_1');
  assert.equal(t.billing_records[0].property_id,'prop');
});
test('asynchronous payment updates pending signup instead of duplicating billing',async()=>{
  const {context:c,tables:t}=setup();
  const s={id:'cs_2',client_reference_id:'hc_customer__prop',customer:'cus_new',subscription:'sub_2',invoice:'in_2',payment_status:'unpaid',amount_total:4900};
  await c.processCheckoutCompleted(s);
  assert.equal(t.subscriptions[0].status,'pending');
  await c.processCheckoutCompleted({...s,payment_status:'paid'});
  assert.equal(t.subscriptions[0].status,'active');
  assert.equal(t.billing_records.length,1);
  assert.equal(t.billing_records[0].status,'paid');
});
test('early subscription invoice is retried until checkout exists',async()=>{
  const {context:c}=setup();
  await assert.rejects(c.processInvoice({id:'in_early',customer:'cus_new',parent:{subscription_details:{subscription:'sub_early',metadata:{app:'property_care_365'}}}},true),/retry invoice/);
});
test('failed renewal reaches original property through current Stripe invoice format',async()=>{
  const {context:c,tables:t}=setup();
  t.subscriptions.push({id:'s_old',customer_id:'customer',stripe_subscription_id:'sub_old',status:'active'});
  t.property_cover.push({subscription_id:'s_old',property_id:'prop',active:true});
  await c.processInvoice({id:'in_failed',customer:'cus_older',parent:{subscription_details:{subscription:'sub_old'}},amount_due:4400,currency:'gbp'},false);
  assert.equal(t.subscriptions[0].status,'past_due');
  assert.equal(t.billing_records[0].customer_id,'customer');
  assert.equal(t.billing_records[0].property_id,'prop');
  assert.equal(t.billing_records[0].amount_pence,4400);
});
test('signature verification accepts valid HMAC and rejects tampering and expiry',async()=>{
  const {context:c}=setup();const body='{"id":"evt_local_test"}',ts=Math.floor(Date.now()/1000);
  const key=await webcrypto.subtle.importKey('raw',new TextEncoder().encode('test-secret'),{name:'HMAC',hash:'SHA-256'},false,['sign']);
  const sig=Buffer.from(await webcrypto.subtle.sign('HMAC',key,new TextEncoder().encode(ts+'.'+body))).toString('hex');
  assert.equal(await c.verifyStripeSignature(body,'t='+ts+',v1='+sig,'test-secret'),true);
  assert.equal(await c.verifyStripeSignature(body+'x','t='+ts+',v1='+sig,'test-secret'),false);
  assert.equal(await c.verifyStripeSignature(body,'t='+(ts-600)+',v1='+sig,'test-secret'),false);
});
test('checkout preserves scheduled dates instead of inventing annual due dates',async()=>{
  const {context:c,tables:t}=setup();
  t.properties[0].next_plumbing_check_due='2026-12-15';
  await c.processCheckoutCompleted({id:'cs_due',client_reference_id:'hc_customer__prop',customer:'cus_new',subscription:'sub_due',invoice:'in_due',payment_status:'paid',amount_total:4900});
  assert.equal(t.properties[0].next_plumbing_check_due,'2026-12-15');
  assert.equal(t.properties[0].next_boiler_service_due,null);
});
test('core membership checkout records £19.99 without changing legacy plans',async()=>{
  const {context:c,tables:t}=setup();
  t.plans.push({id:'core',code:'home_care_core_1999',monthly_price_pence:1999});
  await c.processCheckoutCompleted({id:'cs_core',client_reference_id:'hc_customer__prop',customer:'cus_core',subscription:'sub_core',payment_status:'paid',amount_total:1999,currency:'gbp',metadata:{plan_code:'home_care_core_1999'}});
  assert.equal(t.property_cover[0].plan_id,'core');
  assert.equal(t.property_cover[0].monthly_price_pence,1999);
  assert.equal(t.property_cover[0].discount_percent,0);
  assert.equal(t.billing_records[0].amount_pence,1999);
  assert.equal(t.plans[0].monthly_price_pence,4900);
});
test('additional-property webhook assigns £17.99 plan and records correct payment',async()=>{
  const {context:c,tables:t}=setup();
  t.plans.push({id:'extra',code:'home_care_additional_1799',monthly_price_pence:1799});
  await c.processCheckoutCompleted({id:'cs_extra',client_reference_id:'hc_customer__prop',customer:'cus_extra',subscription:'sub_extra',payment_status:'paid',amount_total:1799,currency:'gbp',metadata:{plan_code:'home_care_additional_1799'}});
  assert.equal(t.property_cover[0].plan_id,'extra');
  assert.equal(t.property_cover[0].monthly_price_pence,1799);
  assert.equal(t.billing_records[0].amount_pence,1799);
});

test('paid invoice syncs billing dates from flexible-billing invoice line',async()=>{
  const {context:c,tables:t}=setup();
  t.subscriptions.push({id:'s_dates',customer_id:'customer',stripe_subscription_id:'sub_dates',status:'pending',current_period_start:null,current_period_end:null});
  t.property_cover.push({subscription_id:'s_dates',property_id:'prop',active:true});
  await c.processInvoice({
    id:'in_dates',customer:'cus_original',
    parent:{subscription_details:{subscription:'sub_dates'}},
    amount_paid:1999,currency:'gbp',
    lines:{data:[{period:{start:1794222040,end:1796814040},parent:{subscription_item_details:{subscription:'sub_dates'}}}]}
  },true);
  assert.equal(t.subscriptions[0].status,'active');
  assert.equal(t.subscriptions[0].current_period_start,new Date(1794222040*1000).toISOString());
  assert.equal(t.subscriptions[0].current_period_end,new Date(1796814040*1000).toISOString());
  assert.equal(t.billing_records.length,1);
});
test('first-payment confirmation is guarded from repeat monthly invoices',()=>{
  const src=fs.readFileSync('supabase/functions/stripe-webhook/index.ts','utf8');
  assert.ok(src.includes('invoice.billing_reason === "subscription_create"'));
  assert.ok(src.includes('Idempotency-Key'));
  assert.ok(src.includes('membership_confirmation_sent'));
  assert.ok(src.includes('annual_callouts_included: 5'));
});

test('customer and owner embedded scripts remain valid JavaScript',()=>{
  for(const path of ['public/app/index.html','public/admin/index.html']){
    const html=fs.readFileSync(path,'utf8');
    const scripts=[...html.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/g)].map(m=>m[1]).filter(Boolean);
    assert.ok(scripts.length>0,path+' missing script');
    for(const script of scripts)new vm.Script('(async()=>{\n'+script.replace(/^\s*import\s+.*?;\s*$/gm,'')+'\n})()', {filename:path});
  }
});

test('only settled positive live membership invoices reach the reporting RPC',async()=>{
 const {context:c,reported,client,tables}=setup();
 tables.plans.push({id:'current',code:'home_care_core_1999',monthly_price_pence:1999});
 const session={id:'cs_fixture',client_reference_id:'hc_customer__prop',customer:'cus_fixture',subscription:'sub_fixture',invoice:'in_fixture',payment_status:'paid',amount_total:1999,currency:'gbp'};
 await c.processCheckoutCompleted(session);
 const invoice={id:'in_fixture',customer:'cus_fixture',subscription:'sub_fixture',status:'paid',amount_paid:1999,amount_remaining:0,currency:'gbp',livemode:true};
 for(const patch of [{livemode:false},{paid_out_of_band:true},{amount_paid:0},{amount_remaining:1},{currency:'usd'},{status:'open'},{subscription:null},{subscription:'sub_other'}]){
   await c.processInvoice({...invoice,...patch},true);
 }
 await c.processInvoice(invoice,false);
 assert.equal(reported.length,0);
 await c.processInvoice(invoice,true);
 assert.equal(reported.length,1);
 assert.equal(reported[0].name,'pc360_attribute_domestic_paid');
 assert.deepEqual({...reported[0].args},{p_invoice:'in_fixture',p_subscription:'sub_fixture',p_stripe_customer:'cus_fixture'});
 client.rpc=()=>{throw Error('unavailable')};
 await assert.doesNotReject(c.processInvoice(invoice,true));
});
