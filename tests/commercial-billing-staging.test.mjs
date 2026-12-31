import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';

const page=readFileSync(new URL('../public/business-preview/billing/index.html',import.meta.url),'utf8');
const terms=readFileSync(new URL('../public/business-preview/billing/terms.html',import.meta.url),'utf8');
const script=page.match(/<script type="module">([\s\S]*?)<\/script>/)[1];
const ORIGIN='https://propertycare360-business-testing.onrender.com',PATH='/business-preview/billing/';
const PROJECT='https://enswcgozxupywqxpvits.supabase.co',VERSION='pc360-commercial-sandbox-test-2026-12-12';
const ids=new Set([...page.matchAll(/\bid="([^"]+)"/g)].map(match=>'#'+match[1]));
function between(start,end){const from=script.indexOf(start),to=script.indexOf(end,from);assert.ok(from>=0&&to>from);return script.slice(from,to);}
const environment=between('const SANDBOX_ORIGIN=','const $=');
function fixture({origin=ORIGIN,path=PATH}={}){
 const elements=new Map(),calls=[],messages=[];
 const element=id=>{
  assert.ok(ids.has(id),'Unknown page element '+id);
  if(!elements.has(id))elements.set(id,{hidden:false,disabled:false,checked:false,textContent:'',value:'',elements:{},listeners:{},dataset:{},isConnected:true,children:[],
   addEventListener(name,fn){this.listeners[name]=fn;},reportValidity(){return true;},focus(){},scrollIntoView(){},reset(){},
   replaceChildren(){this.children=[];},append(child){this.children.push(child);},setAttribute(){},removeAttribute(){}});
  return elements.get(id);
 };
 const f={elements,element,calls,messages,pending:Promise.resolve()};
 const context={URL,URLSearchParams,Date,Number,JSON,Intl,Array,Object,Error,console,
  location:{origin,pathname:path,search:'',hash:'',href:origin+path},history:{replaceState(...args){calls.push(['history',args]);}},
  $:element,message:text=>messages.push(text),client:null,busy:false,verifiedUserId:null,viewRevision:0,
  initialHash:new URLSearchParams(),incomingEstimateRaw:null,recoveryLink:false,recoveryReady:false,
  clear(){context.viewRevision++;context.verifiedUserId=null;},
  refreshEstimateLinks(){},accountEntry(){},needsAppliances:p=>p.service&&p.rows.flat().every(n=>n===0),account(){},syncBillingControls(){},
  sessionStorage:{getItem(){return null;},removeItem(){},setItem(){}},
  localStorage:{getItem(){return null;},removeItem(){},setItem(){}},
  document:{querySelector:element,querySelectorAll(){return [];},createElement(){return {textContent:''};}},
  window:{scrollTo(){}}
 };
 context.run=fn=>{f.pending=Promise.resolve().then(fn);return f.pending;};
 vm.createContext(context);vm.runInContext(environment+'\nthis.env={config,allowedConfig,sandboxReturnUrl};',context);
 f.context=context;return f;
}

test('configuration permits only the exact staging project, origin and page path',()=>{
 const f=fixture(),{allowedConfig,config}=f.context.env;
 assert.equal(allowedConfig(config),true);
 assert.equal(allowedConfig({...config,projectUrl:'https://banoyvyvkbnpbkwktoyo.supabase.co'}),false);
 assert.equal(allowedConfig({...config,projectUrl:PROJECT+'/'}),false);
 assert.equal(allowedConfig({...config,publishableKey:'sk_test_wrong-key-kind'}),false);
 for(const origin of ['https://propertycare360-commercial.onrender.com','https://propertycare360-business-testing.onrender.com.evil.invalid','http://propertycare360-business-testing.onrender.com']){
  f.context.location.origin=origin;assert.equal(allowedConfig(config),false);
 }
 f.context.location.origin=ORIGIN;
 for(const path of ['/','/billing/','/business-preview/staging/','/business-preview/billing/other.html']){
  f.context.location.pathname=path;assert.equal(allowedConfig(config),false);
 }
 f.context.location.pathname=PATH+'index.html';assert.equal(allowedConfig(config),true);
});

test('the whole page binds safely and never imports a client on the wrong host',async()=>{
 const f=fixture({origin:'https://propertycare360-commercial.onrender.com'});
 const context=vm.createContext({...f.context});
 vm.runInContext(script.replace('await initialisePortal();','this.initialisation=initialisePortal();'),context);
 await context.initialisation;
 assert.match(f.element('#message').textContent,/configuration mismatch/);
 assert.equal(f.element('#sandbox-estimate-builder').hidden,true);
});

test('client bootstrap uses the staging URL and a separate session namespace',async()=>{
 const f=fixture();
 const initialisation=between('async function initialisePortal(){','function sandboxEstimate(form)');
 f.context.__testImport=async()=>({createClient:(url,key,options)=>{
  f.calls.push({url,key,options});
  return {auth:{getSession:async()=>({data:{session:null},error:null}),onAuthStateChange(){}}};
 }});
 const injected=initialisation.replace("await import('https://esm.sh/@supabase/supabase-js@2.57.4')",'await __testImport()');
 assert.notEqual(injected,initialisation);
 vm.runInContext(injected+'\nthis.initialise=initialisePortal;',f.context);await f.context.initialise();
 assert.equal(f.calls.length,1);assert.equal(f.calls[0].url,PROJECT);assert.match(f.calls[0].key,/^sb_publishable_/);
 assert.equal(f.calls[0].options.auth.storageKey,'pc360-staging-billing-customer-session-v1');
 assert.equal(f.calls[0].options.auth.detectSessionInUrl,false);
});

test('actual signup, resend and recovery actions always use the nested staging return URL',async()=>{
 const f=fixture(),email={value:'designated-tester@example.invalid',reportValidity(){return true;}};
 f.element('#login-form').elements={email,password:{value:'unused-test-password'}};
 f.element('#signup-form').elements={email,password:{value:'unused-test-password'}};
 f.context.client={auth:{
  signUp:async payload=>{f.calls.push({type:'signup',payload});return {data:{session:null},error:null};},
  resend:async payload=>{f.calls.push({type:'resend',payload});return {error:null};},
  resetPasswordForEmail:async(address,options)=>{f.calls.push({type:'reset',address,options});return {error:null};}
 }};
 vm.runInContext(between("$('#login-form').addEventListener","$('#new-owner-form').addEventListener"),f.context);
 f.element('#signup-form').listeners.submit({preventDefault(){},currentTarget:f.element('#signup-form')});await f.pending;
 f.element('#resend-confirmation').listeners.click();await f.pending;
 f.element('#request-reset').listeners.click();await f.pending;
 assert.equal(f.calls[0].payload.options.emailRedirectTo,ORIGIN+PATH+'?customer=1&checkout=1');
 assert.equal(f.calls[1].payload.options.emailRedirectTo,ORIGIN+PATH+'?customer=1&checkout=1');
 assert.equal(f.calls[2].options.redirectTo,ORIGIN+PATH+'?customer=1&reset=1');
});

test('verified email is required before any organization data is loaded',async()=>{
 const f=fixture();let reads=0;
 f.context.client={auth:{getUser:async()=>({data:{user:{id:'synthetic-user',email_confirmed_at:null}},error:null})},from(){reads++;throw Error('Unexpected data read');}};
 vm.runInContext(between('async function account(){','function isAuthenticationFailure(error)'),f.context);
 await assert.rejects(()=>f.context.account(),error=>error.code==='pc360_auth_required');
 assert.equal(reads,0);
});

test('only sandbox fixture terms and recognized Stripe test-session URLs can open',()=>{
 const f=fixture();
 vm.runInContext(between('function safeBillingTerms(raw)','function billingResume()')+'\nthis.safe={safeBillingTerms,safeBillingRedirect};',f.context);
 const {safeBillingTerms,safeBillingRedirect}=f.context.safe;
 assert.equal(safeBillingTerms(ORIGIN+PATH+'terms.html'),ORIGIN+PATH+'terms.html');
 for(const raw of ['https://commercial.propertycare360.co.uk/terms.html',ORIGIN+PATH+'terms.html?x=1',ORIGIN+PATH+'terms.html#x',ORIGIN+PATH+'terms.html/',ORIGIN+PATH+'different.html'])assert.equal(safeBillingTerms(raw),null);
 for(const raw of ['https://checkout.stripe.com/c/pay/cs_test_example','https://checkout.stripe.com/c/pay/cs_test_example#stripe-fragment'])assert.equal(safeBillingRedirect(raw),raw);
 for(const raw of ['https://billing.stripe.com/p/session?secret=test_example','https://billing.stripe.com/p/session/test_example'])assert.equal(safeBillingRedirect(raw,true),raw);
 for(const raw of ['https://checkout.stripe.com/c/pay/cs_live_example','https://checkout.stripe.com.evil.invalid/c/pay/cs_test_example','https://user:pass@checkout.stripe.com/c/pay/cs_test_example','http://checkout.stripe.com/c/pay/cs_test_example','https://checkout.stripe.com:444/c/pay/cs_test_example'])assert.equal(safeBillingRedirect(raw),null);
 for(const raw of ['https://billing.stripe.com/p/session?secret=live_example','https://billing.stripe.com/p/session/live_example','https://billing.stripe.com/p/session?secret=test_one&secret=test_two','https://billing.stripe.com/p/session?secret=test_one&return_url=https://other.invalid'])assert.equal(safeBillingRedirect(raw,true),null);
});

test('the Stripe g/pay route accepts test sessions and rejects live, malformed or redirected links',()=>{
 const f=fixture();
 vm.runInContext(between('function safeBillingTerms(raw)','function billingResume()')+'\nthis.redirect=safeBillingRedirect;',f.context);
 const check=f.context.redirect;
 const origin='https://checkout.stripe.com';
 const path='/g/pay/cs_test_example';
 for(const suffix of ['', '#stripe-fragment'])assert.equal(check(origin+path+suffix),origin+path+suffix);
 for(const raw of [origin+'/g/pay/cs_live_example',origin+'/g/pay/cs_test_',origin+'/x/pay/cs_test_example',origin+path+'?redirect=https://other.invalid',origin+path+'/unexpected',origin+'.invalid'+path,'https://checkout.stripe.com@other.invalid'+path,'http://checkout.stripe.com'+path])assert.equal(check(raw),null);
 assert.equal(check(origin+path,true),null);
});

test('visible standard controls produce the £79.99 fixture and support fifty properties',()=>{
 const f=fixture();
 vm.runInContext(between('function validateIncomingEstimate(raw)','function freshCheckoutRecord')+between('function applianceQuantity(value)','function propertyQuantities(form)')+between('function sandboxEstimate(form)',"$('#sandbox-estimate-form').addEventListener")+'\nthis.pricing={sandboxEstimate,validateIncomingEstimate};',f.context);
 const form={elements:Object.fromEntries(Object.entries({properties:'1',calls:'5',gas:'6',lpg:'0',oil:'0',cylinder:'0',service:'true'}).map(([name,value])=>[name,{value}]))};
 const selection=f.context.pricing.sandboxEstimate(form),price=f.context.pricing.validateIncomingEstimate(JSON.stringify(selection));
 assert.equal(price.monthly,7999);assert.equal(price.assets,6);assert.equal(selection.grouped,false);assert.equal(selection.review,false);
 form.elements.properties.value='50';const large=f.context.pricing.sandboxEstimate(form);
 assert.equal(large.rows.length,50);assert.ok(large.rows.every(row=>row.join(',')==='6,0,0,0'));
});

test('test notice, exact terms version and absence of operational paths are explicit',()=>{
 assert.match(page,/SANDBOX — FICTIONAL TEST DATA ONLY/);assert.match(terms,/NO REAL MEMBERSHIP CONTRACT/);
 assert.ok(page.includes(VERSION)&&terms.includes(VERSION));
 assert.match(page,/connect-src https:\/\/enswcgozxupywqxpvits\.supabase\.co https:\/\/esm\.sh/);
 for(const forbidden of ['banoyvyvkbnpbkwktoyo','propertycare360-commercial.onrender.com','propertycare360-commercial-website.onrender.com','pc360_prod_','pc360_ss_make_invite','pc360_ss_report_fault','pc360_business_jobs'])assert.ok(!page.includes(forbidden),forbidden);
 for(const match of page.matchAll(/\$\('#([^']+)'\)/g))assert.ok(ids.has('#'+match[1]),'Missing static target #'+match[1]);
 assert.ok(!/\b(?:sk|rk)_(?:live|test)_[A-Za-z0-9]+/.test(page),'Only a public Supabase key belongs in the client');
});

