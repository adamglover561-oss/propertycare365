import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';
const portal=readFileSync(new URL('../../public/commercial-production-admin/index.html',import.meta.url),'utf8');
const marker=portal.indexOf('// Commercial billing UI.');
assert.ok(marker>=0);
const source=portal.slice(portal.indexOf('function validateIncomingEstimate'),portal.indexOf('function freshCheckoutRecord'))+portal.slice(marker,portal.indexOf('await initialisePortal();',marker));
const ORG='10000000-0000-4000-8000-000000000001',OTHER='10000000-0000-4000-8000-000000000002',REQUEST='20000000-0000-4000-8000-000000000001';
const terms='https://propertycare360-commercial-website.onrender.com/terms.html';
const ready=()=>({enabled:true,eligible:true,currency:'GBP',vat_pence:0,monthly_pence:7999,reasons:[],subscription_status:'none',membership_active:false,can_manage_billing:false,terms_url:terms,terms_version:'test-v1',checkout_request_id:null,checkout_status:null});
function fixture(search=''){
 const elements=new Map(),stored=new Map(),calls=[],redirects=[];
 const element=id=>{if(!elements.has(id))elements.set(id,{id,hidden:false,disabled:false,checked:false,textContent:'',value:'',children:[],attrs:{},replaceChildren(){this.children=[];},append(x){this.children.push(x);},removeAttribute(k){delete this.attrs[k];delete this[k];},addEventListener(){}});return elements.get(id);};
 element('#org').value=ORG;element('#membership-editor').hidden=true;
 const f={elements,stored,calls,redirects,reply:()=>({data:ready(),error:null})};
 const context={URL,URLSearchParams,Intl,Date,Number,Error,JSON,console,adminMode:false,verifiedUserId:'user-a',savedEstimateOrg:ORG,viewRevision:1,membershipSaved:true,membershipSelection:{v:1,plan:'professional',calls:5,service:true,grouped:false,review:false,rows:[[6,0,0,0]]},busy:false,
  $:element,role:()=>f.role||'manager',make:(tag,text)=>({tag,textContent:text}),refreshEstimateLinks(){},syncCheckoutJourney(){},
  location:{search,assign:url=>redirects.push(url)},crypto:{randomUUID:()=>REQUEST},
  sessionStorage:{getItem:k=>stored.get(k)||null,setItem:(k,v)=>stored.set(k,v),removeItem:k=>stored.delete(k)},
  client:{functions:{invoke:async(_name,options)=>{calls.push(options.body);return await f.reply(options.body);}}}
 };
 context.run=async fn=>{context.busy=true;try{await fn();}finally{context.busy=false;}};
 vm.createContext(context);vm.runInContext(source+`\nthis.api={refreshBillingStatus,startMembershipCheckout,openMembershipBilling,billingCanStart,renderBillingStatus,syncBillingControls,safeBillingRedirect,safeBillingTerms,resetBillingPanel,selectBillingReturnBusiness,setState:s=>{billingState=s;},getState:()=>billingState,getRequest:()=>billingRequestId};`,context);
 return Object.assign(f,{context,api:context.api,element});
}
test('checkout requires verified manager, saved estimate, closed editor and terms consent',()=>{
 const f=fixture();f.api.setState(ready());assert.equal(f.api.billingCanStart(),false);f.element('#billing-terms-check').checked=true;assert.equal(f.api.billingCanStart(),true);
 f.element('#membership-editor').hidden=false;assert.equal(f.api.billingCanStart(),false);f.element('#membership-editor').hidden=true;
 f.context.membershipSaved=false;assert.equal(f.api.billingCanStart(),false);f.context.membershipSaved=true;f.role='viewer';assert.equal(f.api.billingCanStart(),false);
 f.role='manager';f.context.verifiedUserId=null;assert.equal(f.api.billingCanStart(),false);
});
test('disabled checkout shows honest message without a payment action',async()=>{
 const f=fixture();f.reply=()=>({data:{...ready(),enabled:false,eligible:false,reasons:['checkout_not_enabled']}});await f.api.refreshBillingStatus();
 assert.equal(f.element('#billing-start').hidden,true);assert.match(f.element('#billing-message').textContent,/not available yet/);assert.equal(f.api.billingCanStart(),false);
});
test('no membership activation comes from a success query parameter',async()=>{
 const f=fixture('?customer=1&billing=success&billing_org='+ORG);await f.api.refreshBillingStatus();assert.match(f.element('#billing-message').textContent,/still being checked/);assert.doesNotMatch(f.element('#billing-message').textContent,/Membership active/);
});
test('confirmed active membership is shown from server status',async()=>{
 const f=fixture('?billing=success&billing_org='+ORG);f.reply=()=>({data:{...ready(),eligible:false,membership_active:true,subscription_status:'active',can_manage_billing:true}});await f.api.refreshBillingStatus();assert.match(f.element('#billing-message').textContent,/Membership active/);assert.equal(f.element('#billing-manage').hidden,false);assert.equal(f.element('#billing-start').hidden,true);
});
test('pending checkout displays original price and resumes without a second amount',async()=>{
 const f=fixture();f.api.setState({...ready(),monthly_pence:9583,checkout_request_id:REQUEST,checkout_status:'open',checkout_monthly_pence:7999,checkout_terms_url:terms,checkout_terms_version:'previous-v1'});f.api.renderBillingStatus();
 assert.match(f.element('#billing-price').textContent,/£79\.99/);assert.match(f.element('#billing-message').textContent,/Changes made afterwards are not included/);assert.equal(f.api.billingCanStart(),true);
 f.reply=body=>({data:{status:'checkout',url:'https://checkout.stripe.com/c/pay/example'}});await f.api.startMembershipCheckout();
 assert.equal(f.calls.length,1);assert.equal(f.calls[0].request_id,REQUEST);assert.equal(f.calls[0].accepted_terms_version,'previous-v1');assert.deepEqual(Object.keys(f.calls[0]).sort(),['accepted_terms_version','action','org_id','request_id']);assert.equal(f.redirects[0],'https://checkout.stripe.com/c/pay/example');
});
test('timeout retries reuse the same request without losing the current session',async()=>{
 const f=fixture();f.api.setState(ready());f.element('#billing-terms-check').checked=true;
 f.reply=()=>{throw Error('Network interrupted');};await f.api.startMembershipCheckout();await f.api.startMembershipCheckout();
 assert.equal(f.calls.length,2);assert.equal(f.calls[0].request_id,f.calls[1].request_id);assert.equal(f.context.verifiedUserId,'user-a');assert.equal(f.redirects.length,0);
});
test('busy duplicate click starts one checkout call',async()=>{
 const f=fixture();f.api.setState(ready());f.element('#billing-terms-check').checked=true;let finish;f.reply=()=>new Promise(resolve=>finish=resolve);
 const first=f.api.startMembershipCheckout();await f.api.startMembershipCheckout();assert.equal(f.calls.length,1);finish({data:{status:'checkout',url:'https://checkout.stripe.com/c/pay/example'}});await first;
});
test('unsafe redirect cannot navigate to a foreign site or credential URL',async()=>{
 for(const url of ['javascript:alert(1)','https://checkout.stripe.com.evil.invalid/pay','https://user:pass@checkout.stripe.com/pay','http://checkout.stripe.com/pay']){const f=fixture();f.api.setState(ready());f.element('#billing-terms-check').checked=true;f.reply=()=>({data:{status:'checkout',url}});await f.api.startMembershipCheckout();assert.equal(f.redirects.length,0);}
});
test('stale response cannot populate another organisation or changed account',async()=>{
 const f=fixture();let finish;f.reply=()=>new Promise(resolve=>finish=resolve);const pending=f.api.refreshBillingStatus();f.element('#org').value=OTHER;f.context.savedEstimateOrg=OTHER;f.context.viewRevision++;finish({data:ready()});await pending;assert.equal(f.api.getState(),null);
});
test('an org change during checkout prevents redirect',async()=>{
 const f=fixture();f.api.setState(ready());f.element('#billing-terms-check').checked=true;let finish;f.reply=()=>new Promise(resolve=>finish=resolve);const pending=f.api.startMembershipCheckout();f.context.verifiedUserId='user-b';f.context.viewRevision++;finish({data:{status:'checkout',url:'https://checkout.stripe.com/c/pay/example'}});await pending;assert.equal(f.redirects.length,0);
});
test('unsafe terms or a tax-bearing server response blocks checkout',async()=>{
 const f=fixture();f.api.setState({...ready(),terms_url:'https://other.invalid/terms'});f.element('#billing-terms-check').checked=true;assert.equal(f.api.billingCanStart(),false);
 f.reply=()=>({data:{...ready(),vat_pence:1880}});await f.api.refreshBillingStatus();assert.equal(f.api.getState(),null);assert.equal(f.element('#billing-start').hidden,true);
});
test('payment management requires own billing state and whitelisted Stripe URL',async()=>{
 const f=fixture();f.api.setState({...ready(),enabled:false,eligible:false,can_manage_billing:true});f.reply=()=>({data:{url:'https://billing.stripe.com/p/session/example'}});await f.api.openMembershipBilling();assert.equal(f.calls[0].action,'portal');assert.equal(f.calls[0].org_id,ORG);assert.equal(f.redirects[0],'https://billing.stripe.com/p/session/example');
});
test('a status refresh immediately invalidates an old payable estimate',async()=>{
 const f=fixture();f.api.setState(ready());f.api.renderBillingStatus();let finish;
 f.reply=()=>new Promise(resolve=>finish=resolve);const pending=f.api.refreshBillingStatus();
 f.element('#billing-terms-check').checked=true;
 assert.equal(f.api.billingCanStart(),false);assert.equal(f.element('#billing-start').hidden,true);assert.equal(f.element('#billing-price').textContent,'');
 f.context.membershipSelection={...f.context.membershipSelection,plan:'custom',calls:10,rows:[[1,0,0,0],[0,0,1,0],[0,0,0,1],[0,0,0,1]]};
 finish({data:{...ready(),monthly_pence:9583}});await pending;
 assert.match(f.element('#billing-price').textContent,/£95\.83/);
});
test('active membership shows the subscribed amount rather than an edited draft price',async()=>{
 const f=fixture();f.reply=()=>({data:{...ready(),monthly_pence:9583,subscription_monthly_pence:7999,eligible:false,subscription_status:'active',membership_active:true,can_manage_billing:true}});
 await f.api.refreshBillingStatus();assert.match(f.element('#billing-price').textContent,/£79\.99/);assert.doesNotMatch(f.element('#billing-price').textContent,/95\.83/);
 assert.match(f.element('#billing-message').textContent,/do not change the paid membership automatically/);
});
test('existing subscription never substitutes draft price when paid amount is unavailable',async()=>{
 const f=fixture();f.reply=()=>({data:{...ready(),monthly_pence:9583,eligible:false,subscription_status:'past_due',membership_active:false,can_manage_billing:true}});
 await f.api.refreshBillingStatus();assert.equal(f.element('#billing-price').textContent,'');assert.equal(f.element('#billing-manage').hidden,false);
});
test('payment return selects only a business already available to the authenticated account',()=>{
 const f=fixture('?customer=1&billing=success&billing_org='+OTHER);
 const allowed={value:ORG,options:[{value:ORG},{value:OTHER}]};assert.equal(f.api.selectBillingReturnBusiness(allowed),true);assert.equal(allowed.value,OTHER);
 const denied={value:ORG,options:[{value:ORG}]};assert.equal(f.api.selectBillingReturnBusiness(denied),false);assert.equal(denied.value,ORG);
});
test('payment return message never leaks into another selected business',async()=>{
 const f=fixture('?customer=1&billing=success&billing_org='+OTHER);await f.api.refreshBillingStatus();
 assert.doesNotMatch(f.element('#billing-message').textContent,/still being checked/);
 f.element('#org').value=OTHER;f.context.savedEstimateOrg=OTHER;f.context.viewRevision++;await f.api.refreshBillingStatus();
 assert.match(f.element('#billing-message').textContent,/still being checked/);assert.doesNotMatch(f.element('#billing-message').textContent,/Membership active/);
});
test('unscoped and invalid payment-return queries neither select a business nor imply a payment',async()=>{
 for(const suffix of ['?billing=success','?billing=success&billing_org=invalid','?billing=invalid&billing_org='+OTHER]){
  const f=fixture(suffix),select={value:ORG,options:[{value:ORG},{value:OTHER}]};assert.equal(f.api.selectBillingReturnBusiness(select),false);await f.api.refreshBillingStatus();assert.doesNotMatch(f.element('#billing-message').textContent,/still being checked|Membership active/);
 }
});

test('A saved servicing plan with zero appliances must be corrected before a new payment',async()=>{
 const f=fixture();f.context.membershipSelection={service:true,rows:[[0,0,0,0]]};
 await f.api.refreshBillingStatus();f.element('#billing-terms-check').checked=true;
 assert.equal(f.api.billingCanStart(),false);assert.equal(f.element('#billing-start').hidden,true);
 assert.equal(f.element('#billing-consent').hidden,true);assert.match(f.element('#billing-message').textContent,/add appliances/);
});

test('scheduled cancellation retains paid access until the end date, then a fresh checkout needs new consent',async()=>{
 const f=fixture();
 f.reply=()=>({data:{...ready(),eligible:false,subscription_monthly_pence:7999,subscription_status:'active',membership_active:true,cancel_at_period_end:true,paid_until:'2027-01-12T11:00:00Z'}});
 await f.api.refreshBillingStatus();
 assert.match(f.element('#billing-message').textContent,/12 Jan 2027/);
 assert.equal(f.element('#billing-start').hidden,true);
 f.element('#billing-terms-check').checked=true;
 f.reply=()=>({data:{...ready(),subscription_status:'canceled',membership_active:false}});
 await f.api.refreshBillingStatus();
 assert.match(f.element('#billing-message').textContent,/subscription has ended/);
 assert.equal(f.api.billingCanStart(),false);
 assert.equal(f.element('#billing-terms-check').checked,false);
});

test('a stale portfolio fee cannot start a fresh checkout',()=>{
 const f=fixture();f.api.setState({...ready(),monthly_pence:9400});f.api.renderBillingStatus();
 f.element('#billing-terms-check').checked=true;
 assert.equal(f.api.billingCanStart(),false);
 assert.equal(f.element('#billing-consent').hidden,true);
 assert.equal(f.element('#billing-start').hidden,true);
 assert.equal(f.element('#billing-price').textContent,'');
 assert.match(f.element('#billing-message').textContent,/differ/);
});
