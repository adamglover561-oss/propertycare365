const {test}=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs");
const vm=require("node:vm");
const home=fs.readFileSync("public/index.html","utf8");
const app=fs.readFileSync("public/app/index.html","utf8");
const admin=fs.readFileSync("public/admin/index.html","utf8");
const sql=fs.readFileSync("supabase/attribution-review.sql","utf8");
const homeBlock=home.slice(home.indexOf("(function(){\nfunction pc360Referral"),home.indexOf("})();",home.indexOf("(function(){\nfunction pc360Referral"))+5);
const appBlock=app.slice(app.indexOf("function pc360Referral"),app.indexOf("const el=id=>"));
const origin="https://propertycare360.co.uk";
function journey(ref){
  const links=["/app/?signup=1","/app/","/app/?signup=1#start","https://other.example/app/?signup=1","/privacy/"].map(href=>({href,getAttribute(){return this.href},setAttribute(_,v){this.href=v}}));
  vm.runInNewContext(homeBlock,{URL,URLSearchParams,location:{search:"?ref="+encodeURIComponent(ref),origin,pathname:"/"},document:{querySelectorAll(){return links}}});
  const u=new URL(links[0].href,origin);
  const meta=vm.runInNewContext(appBlock+"\nJSON.stringify(partnerReferral())",{URLSearchParams,location:{search:u.search,origin,pathname:u.pathname}});
  return {links,meta:JSON.parse(meta)};
}
for(const channel of ["tiktok","youtube","google_ads","qr_print","qr_truro"]){
 test(channel+" landing to signup",()=>{
  const {links,meta}=journey(channel);
  assert.equal(links[0].href,"/app/?signup=1&ref="+channel);
  assert.equal(links[1].href,"/app/?ref="+channel);
  assert.equal(links[2].href,"/app/?signup=1&ref="+channel+"#start");
  assert.equal(links[3].href,"https://other.example/app/?signup=1");
  assert.equal(links[4].href,"/privacy/");
  assert.equal(meta.partner_ref,channel);
 });
}
test("untagged signup remains unknown and tags are normalized",()=>{
 assert.equal(journey("").meta.partner_ref,"");
 assert.equal(journey(" YouTube! ").meta.partner_ref,"youtube");
 assert.equal(journey("x".repeat(100)).meta.partner_ref.length,80);
});
test("direct signup and explicit partner name",()=>{
 const meta=JSON.parse(vm.runInNewContext(appBlock+"\nJSON.stringify(partnerReferral())",{URLSearchParams,location:{search:"?signup=1&ref=youtube&partner=Video&gclid=private",origin,pathname:"/app/"}}));
 assert.equal(meta.partner_ref,"youtube");assert.equal(meta.partner_name,"Video");
 assert.equal(meta.partner_first_url,origin+"/app/?ref=youtube");
});
test("integration contracts preserved",()=>{
 assert.match(app,/data:\{full_name:name,phone,\.\.\.partnerReferral\(\)\}/);
 assert.match(app,/client_reference_id","hc_"\+state\.customer\.id\+"__"\+property\.id/);
 assert.match(admin,/rpc\("pc360_marketing_summary"\)/);
 assert.match(sql,/security invoker/i);
 assert.match(sql,/private\.is_home_care_admin\(\)/);
 assert.match(sql,/new\.partner_ref := old\.partner_ref/);
 assert.match(sql,/b\.status='paid'/);
 assert.match(sql,/b\.amount_pence>0/);
 assert.doesNotMatch(homeBlock,/localStorage|sessionStorage/);
 assert.doesNotMatch(appBlock,/localStorage|sessionStorage/);
});

test('verified MRR requires exact invoice subscription identity',()=>{
 assert.match(sql,/pp\.attribution_stripe_subscription_id=s\.stripe_subscription_id/);
 const webhook=fs.readFileSync('supabase/functions/stripe-webhook/index.ts','utf8');
 assert.match(webhook,/attribution_stripe_subscription_id: stripeSubscriptionId/);
});
