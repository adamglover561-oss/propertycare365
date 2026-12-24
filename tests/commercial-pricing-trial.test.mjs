// Node 22+. No network, Stripe account or production access needed.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import {quote as provider} from '../supabase/functions/shared/core.mjs';
const read=path=>readFileSync(new URL('../public/business-preview/'+path,import.meta.url),'utf8');
const page=read('commercial/pricing.html'),account=read('billing/index.html');
function extract(html,start,end,name){
 const a=html.indexOf(start), b=html.indexOf(end,a);
 assert.ok(a>=0&&b>a);
 return vm.runInNewContext(html.slice(a,b)+'\n'+name);
}
const calculator=extract(page,'const rates=','const publicEstimateStorageKey','quote');
const portal=extract(account,'function validateIncomingEstimate','function freshCheckoutRecord','validateIncomingEstimate');
const published=n=>n<=25?2900:n<=50?2900+(n-25)*80:4900+60*(n-50);
const trial=n=>n<6?1499:n<16?2499:published(n);
test('the 1–100 property ladder matches quotes, the portal and billing across 8,400 selections',()=>{
 let total=0;
 for(let n=1;n<=100;n++){
  const rows=Array.from({length:n},(_,i)=>[1+i%2,i%3,i%4,i%5]);
  const assets=rows.map(([gas,lpg,oil,cylinder])=>({gas,lpg,oil,cylinder}));
  const annual=rows.reduce((s,[g,l,o,c])=>s+(g+l)*8000+o*11000+c*9000,0);
  for(let calls=0;calls<=20;calls++)for(const service of [true,false])for(const review of [true,false]){
   const p={v:1,plan:'custom',rows,calls,service,grouped:service&&review,review};
   const q=calculator(assets,calls,review,p.grouped,service),a=portal(JSON.stringify(p));
   const extra=Math.ceil((calls*6000+(service?annual:0))/12);
   assert.equal(q.platform,trial(n));assert.equal(q.monthly,trial(n)+extra);
   assert.equal(q.monthly,a.monthly);assert.equal(q.monthly,provider(p,true).monthly_pence);
   assert.equal(q.billedAnnual,12*q.monthly);assert.equal(q.discount,0);
   assert.equal(provider(p).monthly_pence,published(n)+extra);
   total++;
  }
 }
 assert.equal(total,8400);
});
test('tier boundaries charge by location, with unchanged appliance and attendance prices',()=>{
 for(const [n,fee] of [[1,1499],[5,1499],[6,2499],[15,2499],[16,2900],[25,2900],[26,2980],[45,4500],[50,4900],[51,4960],[100,7900]]){
   const p={v:1,plan:'custom',rows:Array.from({length:n},()=>[0,0,0,0]),calls:0,service:false,grouped:false,review:false};
   assert.equal(provider(p,true).monthly_pence,fee);
 }
 for(const [row,monthly] of [[[1,0,0,0],4666],[[6,0,0,0],7999],[[0,1,0,0],4666],[[0,0,1,0],4916],[[0,0,0,1],4749]]){
   const p={v:1,plan:'professional',rows:[row],calls:5,service:true,grouped:false,review:false};
   assert.equal(portal(JSON.stringify(p)).monthly,monthly);
 }
});
test('every demo loads the correct true price independent of price query strings',()=>{
 const init=vm.runInNewContext(page.slice(page.indexOf('function initialPublicEstimate'),page.indexOf('function savePublicEstimate'))+'\ninitialPublicEstimate',{URLSearchParams});
 for(const [name,n,price] of [['single',1,4666],['six',1,7999],['multi',6,8999],['agency',50,41984],['park',45,44500]]){
  const {estimate}=init('','?example='+name+'&price=1',null);assert.equal(estimate.rows.length,n);assert.equal(portal(JSON.stringify(estimate)).monthly,price);
 }
});
test('a stale price cannot enable a new test checkout',()=>{
 const p={v:1,plan:'professional',rows:[[6,0,0,0]],service:true,grouped:false,calls:5,review:false};
 const valid=vm.runInNewContext(account.slice(account.indexOf('function matchesTrialEstimate'),account.indexOf('function billingCanStart'))+'\nmatchesTrialEstimate',{membershipSelection:p,validateIncomingEstimate:portal});
 assert.ok(valid({monthly_pence:7999}));assert.ok(!valid({monthly_pence:9400}));assert.ok(!valid(null));
});
