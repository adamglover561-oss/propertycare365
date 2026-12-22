import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';

const portal=readFileSync(new URL('../../public/commercial-production-admin/index.html',import.meta.url),'utf8');
const storage=portal.slice(portal.indexOf("const estimateStorageKey="),portal.indexOf('// Keep account managers'));
const propertySubmit=portal.slice(portal.indexOf("function applianceQuantity(value)"),portal.indexOf("function propertyDetailsPanel(property,org)"));
const journey=portal.slice(portal.indexOf('// Checkout journey:'),portal.indexOf('await initialisePortal();'));
const ORG='10000000-0000-4000-8000-000000000001',OTHER='10000000-0000-4000-8000-000000000002';
const selected={v:1,plan:'professional',rows:[[6,0,0,0]],calls:5,service:true,grouped:false,review:false};
const ready=()=>({enabled:true,eligible:true,currency:'GBP',vat_pence:0,monthly_pence:7999,reasons:[],subscription_status:'none',membership_active:false,can_manage_billing:false,terms_url:'https://commercial.propertycare360.co.uk/terms.html',terms_version:'test-v1',checkout_request_id:null,checkout_status:null});

function fixture({query='',hash='',session=new Map(),local=new Map()}={}){
 const elements=new Map(),views=[],calls=[],redirects=[],reads=[];
 const element=id=>{
  if(!elements.has(id))elements.set(id,{id,hidden:false,disabled:false,checked:false,value:'',textContent:'',children:[],listeners:{},elements:{},dataset:{},reportValidity(){return true;},reset(){for(const [name,input] of Object.entries(this.elements))input.value=name.endsWith('Qty')?'0':'';},
   replaceChildren(){this.children=[];},append(child){this.children.push(child);},removeAttribute(key){delete this[key];},
   addEventListener(name,fn){this.listeners[name]=fn;},scrollIntoView(){this.scrolled=true;},focus(){this.focused=true;}});
  return elements.get(id);
 };
 element('#org').selectedOptions=[{textContent:'Offline Org'}];element('#org').value=ORG;element('#membership-editor').hidden=true;
 element('#property-form').elements={propertyName:{value:'',focus(){}},postcode:{value:''},gasQty:{value:'0'},lpgQty:{value:'0'},oilQty:{value:'0'},cylinderQty:{value:'0'},type:{value:'commercial'},fuel:{value:'gas'}};
 const asStorage=map=>({getItem:key=>map.get(key)||null,setItem:(key,value)=>map.set(key,value),removeItem:key=>map.delete(key)});
 const f={element,elements,session,local,views,calls,redirects,reads,messages:[],writes:[],reply:()=>({data:ready()}),appliances:[]};
 const context={window:{},URL,URLSearchParams,Intl,Date,Number,Array,Object,Error,JSON,console,
  $:element,make:(tag,text)=>({tag,textContent:text}),adminMode:false,isOperator:false,validInvite:false,recoveryLink:false,
  initialHash:new URLSearchParams(hash),verifiedUserId:'user-a',viewRevision:1,busy:false,currentProperties:[{id:'p1'}],
  applianceKinds:{gas:'Gas boiler',lpg:'LPG boiler',oil:'Oil boiler',cylinder:'Unvented cylinder'},role:()=>f.role||'manager',refreshEstimateLinks(){},refreshPropertyTotal(){},customerView:view=>views.push(view),
  membershipSummary:selection=>selection.rows.length+' properties',
  sessionStorage:asStorage(session),localStorage:asStorage(local),
  location:{search:query,hash:'#'+hash,origin:'https://propertycare360-commercial.onrender.com',href:'https://propertycare360-commercial.onrender.com/'+query+'#'+hash,assign:url=>redirects.push(url)},
  history:{replaceState(){}},crypto:{randomUUID:()=>OTHER},
  message:value=>f.messages.push(value),portfolio:async()=>{context.currentProperties=[{id:'p1'}];},
  client:{rpc:async(name,payload)=>{f.writes.push({name,payload});return f.writeReply?f.writeReply():{data:'p1',error:null};},functions:{invoke:async(_name,{body})=>{calls.push(body);return f.reply(body);}},from(table){
   assert.equal(table,'pc360_business_appliances');const filters=[];
   return {select(columns){assert.equal(columns,'property_id,kind');return this;},eq(key,value){filters.push([key,value]);return this;},order(key){assert.equal(key,'id');return this;},async range(from,to){reads.push({filters,from,to});return f.readReply?f.readReply(from,to):{data:f.appliances.slice(from,to+1),error:null};}};
  }},
 };
 context.run=fn=>{context.busy=true;f.pending=(async()=>{try{return await fn();}finally{context.busy=false;}})();return f.pending;};
 vm.createContext(context);
 vm.runInContext(storage+journey+propertySubmit+`\nthis.api={continueMembershipCheckout,prefillNextCheckoutProperty,remainingCheckoutRows,checkoutJourneyContext,showCheckoutProperties,setCheckoutIntent,hasCheckoutIntent,clearCheckoutIntent,selectCheckoutBusiness,showIncomingEstimate,discardEstimate,storedIncomingEstimate,safeBillingTerms,billingCanStart,startMembershipCheckout,prepare:(selection,saved=true)=>{membershipSelection=selection;membershipSaved=saved;savedEstimateOrg=$('#org').value;},incoming:()=>({raw:incomingEstimateRaw,checkout:incomingCheckout}),getState:()=>billingState};`,context);
 context.api.prepare(structuredClone(selected));
 return Object.assign(f,{context,api:context.api});
}

test('finished property and appliance setup opens the review with the exact server price, without creating checkout',async()=>{
 const f=fixture();assert.equal(await f.api.continueMembershipCheckout({onlyIfReady:true}),true);
 assert.deepEqual(f.views,['home']);assert.match(f.element('#billing-price').textContent,/£79\.99\/month/);
 assert.equal(f.element('#billing-heading').focused,true);assert.equal(f.element('#billing-terms-check').checked,false);
 assert.deepEqual(f.calls.map(call=>call.action),['status']);assert.equal(f.redirects.length,0);assert.equal(f.api.billingCanStart(),false);
});

test('disabled checkout still opens an honest review after property completion, with no payment action',async()=>{
 const f=fixture();f.reply=()=>({data:{...ready(),enabled:false,eligible:false,reasons:['checkout_not_enabled']}});
 assert.equal(await f.api.continueMembershipCheckout({onlyIfReady:true}),true);assert.deepEqual(f.views,['home']);
 assert.match(f.element('#billing-message').textContent,/currently unavailable/);assert.equal(f.element('#billing-start').hidden,true);assert.equal(f.redirects.length,0);
});

test('unfinished portfolio remains in property setup and preserves the first calculator quantities',async()=>{
 const f=fixture();f.context.currentProperties=[];f.reply=()=>({data:{...ready(),eligible:false,reasons:['add_matching_properties']}});
 assert.equal(await f.api.continueMembershipCheckout(),false);assert.deepEqual(f.views,['properties']);
 assert.equal(f.element('#property-form').elements.gasQty.value,6);assert.equal(f.element('#property-form').elements.oilQty.value,0);assert.equal(f.api.hasCheckoutIntent(),true);
 assert.match(f.element('#property-checkout-hint').textContent,/carried over/);assert.equal(f.redirects.length,0);
});

test('multi-property setup finds the unrecorded quantities even when properties were entered in a different order',async()=>{
 const f=fixture();f.api.prepare({...selected,rows:[[1,0,0,0],[0,0,1,0],[0,0,0,2]]});
 f.context.currentProperties=[{id:'oil'},{id:'gas'}];f.appliances=[{property_id:'oil',kind:'oil'},{property_id:'gas',kind:'gas'}];
 await f.api.prefillNextCheckoutProperty(f.api.checkoutJourneyContext());
 assert.equal(f.element('#property-form').elements.cylinderQty.value,2);assert.equal(f.element('#property-form').elements.gasQty.value,0);
 assert.deepEqual(f.reads[0].filters,[['org_id',ORG]]);
});

test('identical appliance rows are consumed once per recorded property',()=>{
 const f=fixture();const result=f.api.remainingCheckoutRows([[1,0,0,0],[1,0,0,0],[0,0,1,0]],[[1,0,0,0]]);
 assert.deepEqual(JSON.parse(JSON.stringify(result)),[[1,0,0,0],[0,0,1,0]]);
 assert.equal(f.api.remainingCheckoutRows([[1,0,0,0]],[[2,0,0,0]]),null);
});

test('mismatched actual appliances never invent a next-property mapping',async()=>{
 const f=fixture();f.api.prepare({...selected,rows:[[1,0,0,0],[0,0,1,0]]});f.appliances=[{property_id:'p1',kind:'cylinder'}];
 await f.api.prefillNextCheckoutProperty(f.api.checkoutJourneyContext());assert.equal(f.element('#property-form').elements.oilQty.value,'0');
 assert.match(f.element('#property-checkout-hint').textContent,/Check the recorded appliance quantities/);
});

test('existing unsaved property input is never overwritten by retrying the journey',async()=>{
 const f=fixture();f.context.currentProperties=[];const form=f.element('#property-form');form.elements.propertyName.value='New draft';form.elements.gasQty.value='3';
 await f.api.prefillNextCheckoutProperty(f.api.checkoutJourneyContext());assert.equal(form.elements.gasQty.value,'3');assert.equal(form.elements.propertyName.value,'New draft');
});

test('typing while appliance data loads also prevents automatic quantity replacement',async()=>{
 const f=fixture();f.api.prepare({...selected,rows:[[1,0,0,0],[0,0,1,0]]});let finish;f.readReply=()=>new Promise(resolve=>finish=resolve);
 const pending=f.api.prefillNextCheckoutProperty(f.api.checkoutJourneyContext());f.element('#property-form').elements.oilQty.value='4';
 finish({data:[{property_id:'p1',kind:'gas'}]});await pending;assert.equal(f.element('#property-form').elements.oilQty.value,'4');
});

test('large portfolios page appliance reads instead of silently truncating quantities',async()=>{
 const f=fixture();const rows=Array.from({length:26},()=>[20,0,0,0]);rows.push([0,0,0,1]);f.api.prepare({...selected,rows});
 f.context.currentProperties=Array.from({length:26},(_,i)=>({id:'p'+i}));f.appliances=f.context.currentProperties.flatMap(p=>Array.from({length:20},()=>({property_id:p.id,kind:'gas'})));
 await f.api.prefillNextCheckoutProperty(f.api.checkoutJourneyContext());assert.deepEqual(f.reads.map(r=>[r.from,r.to]),[[0,499],[500,999]]);assert.equal(f.element('#property-form').elements.cylinderQty.value,1);
});

test('a changed account or organisation never receives a pending checkout navigation',async()=>{
 for(const change of ['user','org']){const f=fixture();let finish;f.reply=()=>new Promise(resolve=>finish=resolve);const pending=f.api.continueMembershipCheckout();
  if(change==='user')f.context.verifiedUserId='user-b';else f.element('#org').value=OTHER;f.context.viewRevision++;
  finish({data:ready()});await pending;assert.deepEqual(f.views,[]);assert.equal(f.redirects.length,0);
 }
});

test('active memberships do not bounce to checkout when another property is added',async()=>{
 const f=fixture();f.api.setCheckoutIntent();f.reply=()=>({data:{...ready(),eligible:false,membership_active:true,subscription_status:'active',reasons:['subscription_exists']}});
 assert.equal(await f.api.continueMembershipCheckout({onlyIfReady:true}),false);assert.deepEqual(f.views,[]);assert.equal(f.api.hasCheckoutIntent(),false);assert.equal(f.redirects.length,0);
});

test('stale, foreign and inaccessible saved business intents cannot choose another account',()=>{
 const f=fixture();f.api.setCheckoutIntent();assert.equal(f.api.hasCheckoutIntent(),true);const chooser={value:OTHER,options:[{value:ORG},{value:OTHER}]};
 assert.equal(f.api.selectCheckoutBusiness(chooser),true);assert.equal(chooser.value,ORG);
 f.context.verifiedUserId='user-b';assert.equal(f.api.hasCheckoutIntent(),false);assert.equal(f.api.selectCheckoutBusiness(chooser),false);
 f.context.verifiedUserId='user-a';assert.equal(f.api.selectCheckoutBusiness({value:OTHER,options:[{value:OTHER}]}),false);
});

test('checkout selection survives email confirmation in another tab without credentials or customer names',()=>{
 const local=new Map(),hash=new URLSearchParams({estimate:JSON.stringify(selected)}).toString();
 const first=fixture({query:'?customer=1&checkout=1',hash,local});first.api.showIncomingEstimate();
 assert.equal(first.api.incoming().checkout,true);assert.equal(local.size,1);assert.doesNotMatch([...local.values()][0],/user-a|propertyName|access_token/);
 const next=fixture({query:'?customer=1',hash:'access_token=not-used&type=signup',local});next.api.showIncomingEstimate();
 assert.deepEqual(JSON.parse(next.api.incoming().raw),selected);assert.equal(next.api.incoming().checkout,true);
});

test('expired or invalid anonymous drafts are not resumed',()=>{
 for(const draft of [{raw:JSON.stringify(selected),at:Date.now()-86400001,checkout:true},{raw:'not-json',at:Date.now(),checkout:true}]){
  const local=new Map([['pc360-commercial-checkout-draft-v1',JSON.stringify(draft)]]);const f=fixture({local});f.api.showIncomingEstimate();
  assert.equal(f.api.incoming().raw,null);assert.equal(local.size,0);
 }
});

test('clearing the imported estimate removes both the draft and scoped checkout intent',()=>{
 const f=fixture({query:'?customer=1&checkout=1',hash:new URLSearchParams({estimate:JSON.stringify(selected)}).toString()});f.api.showIncomingEstimate();f.api.setCheckoutIntent();
 f.api.discardEstimate({type:'click'});assert.equal(f.api.incoming().raw,null);assert.equal(f.api.hasCheckoutIntent(),false);assert.equal(f.local.size,0);
});

test('only exact commercial origins are accepted for terms, including the branded address',()=>{
 const f=fixture();assert.equal(f.api.safeBillingTerms('https://commercial.propertycare360.co.uk/terms.html'),'https://commercial.propertycare360.co.uk/terms.html');
 for(const url of ['https://commercial.propertycare360.co.uk.evil.invalid/terms','http://commercial.propertycare360.co.uk/terms','https://name@commercial.propertycare360.co.uk/terms','https://commercial.propertycare360.co.uk/','https://commercial.propertycare360.co.uk/terms#injected'])assert.equal(f.api.safeBillingTerms(url),null);
});


test('the real property save handler advances to checkout review after its property and appliances are confirmed',async()=>{
 const f=fixture();f.context.currentProperties=[];const form=f.element('#property-form');form.elements.propertyName.value='Greyhouse';form.elements.gasQty.value='6';
 form.listeners.submit({preventDefault(){},currentTarget:form});await f.pending;
 assert.equal(f.writes.length,1);assert.equal(f.writes[0].name,'pc360_add_property_with_appliances');assert.equal(f.writes[0].payload.p_gas,6);assert.equal(f.writes[0].payload.p_org,ORG);
 assert.deepEqual(f.views,['home']);assert.equal(f.redirects.length,0);assert.deepEqual(f.calls.map(call=>call.action),['status']);assert.match(f.element('#billing-price').textContent,/£79\.99/);
});

test('an unconfirmed property save keeps the entered details and never advances to checkout',async()=>{
 const f=fixture();const form=f.element('#property-form');form.elements.propertyName.value='Draft property';form.elements.gasQty.value='6';f.writeReply=()=>({data:null,error:{code:'network'}});
 form.listeners.submit({preventDefault(){},currentTarget:form});await f.pending;
 assert.equal(form.elements.propertyName.value,'Draft property');assert.equal(form.elements.gasQty.value,'6');assert.deepEqual(f.views,[]);assert.equal(f.calls.length,0);
});

test('changing account while a property saves never clears the new account form or opens its checkout',async()=>{
 const f=fixture();const form=f.element('#property-form');form.elements.propertyName.value='Original property';let finish;f.writeReply=()=>new Promise(resolve=>finish=resolve);
 form.listeners.submit({preventDefault(){},currentTarget:form});f.context.verifiedUserId='new-user';f.context.viewRevision++;form.elements.propertyName.value='New account draft';finish({data:'p1'});await f.pending;
 assert.equal(form.elements.propertyName.value,'New account draft');assert.deepEqual(f.views,[]);assert.equal(f.calls.length,0);
});

test('even an intentionally edited all-zero property draft is preserved',async()=>{
 const f=fixture();f.context.currentProperties=[];const form=f.element('#property-form');form.listeners.input({currentTarget:form});
 await f.api.prefillNextCheckoutProperty(f.api.checkoutJourneyContext());assert.equal(form.elements.gasQty.value,'0');
});

test('unknown URL fields are discarded before storing an anonymous checkout draft',()=>{
 const f=fixture({query:'?customer=1&checkout=1',hash:new URLSearchParams({estimate:JSON.stringify({...selected,token:'secret-like-value',address:'Private address'})}).toString()});f.api.showIncomingEstimate();
 assert.deepEqual(JSON.parse(f.api.incoming().raw),selected);assert.doesNotMatch([...f.local.values()][0],/secret-like-value|Private address|token/);
});
