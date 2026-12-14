const fs=require('node:fs'), vm=require('node:vm'),assert=require('node:assert/strict');
// Run against generated data, or an isolated rollback-only SQL fixture.
function fixture(){
 const k={};for(const key of ['org','let','caravan','facility','manager','staff','eng','operator','unknown','routine','heating_hot_water','active_leak','safety_concern'])k[key]=crypto.randomUUID();
 const properties=['caravan','let','facility'].map((name,i)=>({id:k[name],name:'QA '+name,property_type:['caravan','holiday_let','shared_facility'][i],org_id:k.org}));
 const jobs=['heating_hot_water','active_leak','safety_concern','routine','unknown'].map((impact,i)=>({
  id:k[impact],org_id:k.org,property_id:properties[[0,0,1,1,2][i]].id,issue:'QA rollback '+impact,reported_impact:impact,
  created_at:new Date().toISOString(),status:'New',...(!i?{appliance_model:'Test model QA',fault_code:'TEST1',fault_context:'Test symptoms only',guest_arrival:new Date(Date.now()+86400000).toISOString().slice(0,10)}:{})
 }));
 const board=properties.map((p,i)=>({location_name:p.name,location_id:p.id,location_type:p.property_type,open_jobs:[2,2,1][i],urgent_jobs:[2,1,0][i]}));
 const resolved=jobs.map(j=>j.id!==k.active_leak?j:{...j,status:'Completed',completed_at:new Date().toISOString(),completion_outcome:'resolved',completion_summary:'QA only engineer completion'});
 return {k,jobs,properties,adminjobs:jobs,board,locations:properties.slice(0,2),myfaults:jobs.slice(1,3),resolved,finished:resolved.slice(1,3),assigned:[{...jobs[1],status:'Planned'}]};
}
const d=process.argv[3]?JSON.parse(fs.readFileSync(process.argv[3],'utf8')):fixture(),k=d.k;
const html=fs.readFileSync(process.argv[2]||'public/commercial-production-admin/index.html','utf8');
const src=html.split('<script type="module">')[1].split('await initialisePortal();')[0];
class Elem{
 constructor(tag){this.tag=tag;this.hidden=false;this.isConnected=true;this.disabled=false;this.value='';this.dataset={};this.style={};this.handlers={};this.children=[];this.classList={add(){},remove(){},toggle(){}};this.label=null;this.valid=true}
 set textContent(t){this.txt=t; this.children=[]}
 get textContent(){return [this.txt||'', ...this.children.map(a=>typeof a==='string'?a:a.textContent)].join(' ')}
 append(...a){for(const c of a){if(typeof c==='object')c.parent=this; this.children.push(c)}}
 prepend(...a){this.children.unshift(...a)}
 replaceChildren(...a){this.txt='';this.children=[];this.append(...a)}
 setAttribute(){} removeAttribute(){} focus(){this.focused=true} scrollIntoView(){} select(){} checkValidity(){return this.valid}
 addEventListener(t,fn){(this.handlers[t]??=[]).push(fn)}
 fire(t){let stop=false;for(const f of this.handlers[t]||[]){f({target:this,currentTarget:this,preventDefault(){},stopImmediatePropagation(){stop=true}});if(stop)break;}}
 after(...a){if(!this.parent)this.extra=a;else this.parent.children.splice(this.parent.children.indexOf(this)+1,0,...a)}
 closest(s){return s==='label'?(this.label??=new Elem('label')):null}
 querySelectorAll(t){return this.children.flatMap(c=>typeof c==='object'?[...(c.tag===t?[c]:[]),...c.querySelectorAll(t)]:[])}
 querySelector(t){return this.querySelectorAll(t)[0]||null}
 get firstElementChild(){return this.children[0]||new Elem('span')}
 get options(){return this.children}
 get selectedOptions(){return [{textContent:'Test'}]}
 setCustomValidity(t){this.valid=!t}
 reportValidity(){return this.valid}
 reset(){this.fire('reset');for(const el of Object.values(this.elements||{}))el.value='';this.wasReset=true}
}
const els={},get=s=>els[s]??=newEl(s);
function newEl(s){const e=new Elem('div');e.id=s.slice(1);e.elements=new Proxy({},{get(t,key){return t[key]??=new Elem(key)}});return e}
const document={hidden:true,querySelector:get,getElementById:s=>get('#'+s),querySelectorAll:()=>[],createElement:(s)=>new Elem(s),createTextNode:t=>t,addEventListener(){},body:new Elem('body'),documentElement:new Elem('html')};
const storage=()=>{const m=new Map;return {setItem:(k,v)=>m.set(k,v),getItem:k=>m.get(k),removeItem:k=>m.delete(k)}};
const ok=data=>({data,error:null}),delay=n=>new Promise(r=>setTimeout(r,n));
const log=[],ctx={console,document,TextEncoder,crypto,localStorage:storage(),sessionStorage:storage(),location:new URL('https://propertycare360-commercial.onrender.com/?customer=1'),URL,URLSearchParams,history:{replaceState(){}},addEventListener(){},setTimeout,clearTimeout,setInterval(){},clearInterval(){},requestAnimationFrame:f=>f(),structuredClone,confirm:()=>false, navigator:{locks:{request:async(k,fn)=>fn()},clipboard:{writeText:async x=>ctx.copied=x}},d,k,mode:'manager',jobs:d.jobs,staff:d.myfaults,sites:d.locations};
ctx.window=ctx;
const fake={
 auth:{getUser:async()=>ctx.noSession?ok({user:null}):ok({user:{id:k[ctx.mode]}})},
 rpc(name,p){
  if(name==='pc360_ss_report_fault_once'){
   log.push(p);
   if(ctx.lost){ctx.lost=false;return Promise.reject(new Error('dropped response'))}
   return Promise.resolve(ok(p.p_request))
  }
  if(name==='pc360_ss_my_faults')return {order(){return this},range:async(a,b)=>ok(ctx.staff.slice(a,b+1))};
  if(name==='pc360_commercial_park_readiness')return {range:async()=>ok(d.board)};
  return ok(({pc360_ss_my_locations:ctx.sites,pc360_ss_my_faults:ctx.staff,pc360_prod_notification_enabled:true,pc360_prod_enrolment_status:true})[name]||[])
 },
 from(name){
  let a=({pc360_business_jobs:ctx.jobs,pc360_business_properties:d.properties,pc360_business_orgs:[{id:k.org,name:'Internal test'}],pc360_business_job_assignments:[{job_id:k.active_leak,engineer_user_id:k.eng}],pc360_business_engineers:[{user_id:k.eng,display_name:'Test engineer'}]})[name]||[];
  const proxy=new Proxy({},{get(_,k){
   if(k==='then')return resolve=>resolve(ok([...a]));
   if(k==='limit')return n=>{a=a.slice(0,n);return proxy};
   if(k==='range')return (start,last)=>{a=a.slice(start,last+1);return proxy};
   if(k==='maybeSingle')return async()=>ok(a[0]||null);
   if(k==='in')return(f,v)=>{a=a.filter(x=>v.includes(x[f]));return proxy};
   if(k==='eq')return(f,v)=>{a=a.filter(x=>x[f]===v);return proxy};
   return ()=>proxy
  }});return proxy;
 }
};
ctx.fake=fake;vm.createContext(ctx);const run=s=>vm.runInContext(s,ctx);
run(src+"\nclient=fake;members=[{org_id:k.org,role:'manager'}];currentProperties=d.properties;$('#org').value=k.org;$('#account').hidden=false;$('#operator').hidden=true;$('#engineer').hidden=true;fillFaultLocations($('#job-form').elements.property,currentProperties)");
const settle=async()=>{for(let i=0;run('busy');i++){if(i>160)throw Error('timeout');await delay(4)}};
const submit=async(f,twice=false)=>{f.fire('submit');if(twice)f.fire('submit');await settle()};
const set=(form,r,more={})=>{const x=form.elements;for(const [name,value]of Object.entries({issue:r.issue,impact:r.reported_impact,property:r.property_id,model:r.appliance_model||'',code:r.fault_code||'',context:r.fault_context||'',arrival:r.guest_arrival||'',...more}))x[name].value=value;x.issue.fire('input');x.impact.fire('change')};
(async()=>{
 const form=get('#job-form'),receipt=get('#fault-alert-delivery'),staff=get('#staff-report'),sr=get('#staff-receipt');
 assert.equal(form.elements.property.querySelectorAll('optgroup').length,3);
 const heating=d.jobs.find(x=>x.reported_impact==='heating_hot_water'),leak=d.jobs.find(x=>x.reported_impact==='active_leak');
 set(form,heating,{issue:'    '});await submit(form);assert.equal(log.length,0);assert(!form.elements.issue.valid);
 set(form,heating,{property:''});await submit(form);assert.equal(log.length,0);
 console.log('PASS blank descriptions and missing manager property stopped');
 set(form,heating);assert(!form.elements.impact.label.extra[0].hidden);
 ctx.lost=true;await submit(form,true);assert.equal(log.length,1);assert.equal(form.elements.issue.value,heating.issue);
 assert.match(receipt.textContent,/Submission not confirmed/);assert.match(receipt.textContent,/call your agreed/);
 await submit(form,true);assert.equal(log.length,2);assert.equal(log[1].p_request,log[0].p_request);
 assert.equal(log[1].p_org,k.org);assert.equal(log[1].p_property,k.caravan);assert.equal(log[1].p_model,'Test model QA');assert.equal(log[1].p_code,'TEST1');assert.equal(log[1].p_guest_arrival,heating.guest_arrival);assert.equal(log[1].p_context,heating.fault_context);
 assert(receipt.textContent.includes(log[1].p_request));assert.match(receipt.textContent,/No visit is booked/);receipt.querySelector('button').fire('click');assert.equal(ctx.copied,log[1].p_request);
 set(form,heating);await submit(form);assert.equal(log[2].p_request,log[1].p_request);
 ctx.confirm=()=>true;set(form,heating);await submit(form);assert.notEqual(log[3].p_request,log[2].p_request);
 console.log('PASS double tap, lost response, same-reference retry, explicit new report, clipboard and appliance details');
 set(form,d.jobs.find(x=>x.reported_impact==='routine'));await submit(form);assert.match(receipt.textContent,/No visit or email delivery is confirmed/);assert(!receipt.textContent.includes('Call your agreed'));
 assert.equal(get('#dashboard-jobs').textContent.trim(),'5');
 const company=get('#customer-jobs');assert(company.textContent.includes(k.active_leak));
 const board=get('#park-readiness-cards');assert.equal(board.querySelectorAll('article').length,3);
 console.log('PASS manager receipt, history and three property groups');
 ctx.mode='staff';await run('refreshReporter()');assert.equal(staff.elements.property.value,'');assert.equal(staff.elements.property.children.length,3);
 set(staff,leak,{issue:'  '});let before=log.length;await submit(staff);assert.equal(log.length,before);set(staff,leak);await submit(staff,true);assert.equal(log.length,before+1);
 assert.equal(log.at(-1).p_property,k.caravan);for(const key of ['p_org','p_model','p_code','p_guest_arrival','p_context'])assert.equal(log.at(-1)[key],null);
 assert.match(sr.textContent,/No visit is booked/);assert(sr.textContent.includes(log.at(-1).p_request));assert(get('#staff-jobs').textContent.includes(k.active_leak));
 ctx.staff=d.finished;await run('refreshReporter()');assert.match(get('#staff-jobs').textContent,/Completed/);
 ctx.sites=[d.locations[0]];await run('refreshReporter()');assert.equal(staff.elements.property.value,d.locations[0].id);
 console.log('PASS staff form fields, single-site selection, two-site choice and completion history');
 ctx.noSession=true;set(staff,leak);before=log.length;await submit(staff);assert.equal(log.length,before);assert.match(sr.textContent,/Request not sent/);ctx.noSession=false;
 const locks=ctx.navigator.locks;ctx.navigator.locks=null;await submit(staff);assert.equal(log.length,before);assert.match(sr.textContent,/No request sent/);ctx.navigator.locks=locks;
 console.log('PASS session loss and unavailable cross-tab locks show no request sent');
 ctx.mode='operator';ctx.jobs=d.adminjobs;await run('isOperator=true;assignmentSupport=true;ownerJobs()');
 const admin=get('#owner-jobs');assert.match(admin.textContent,/3 urgent requests need review/);assert.equal(admin.querySelectorAll('article').length,5);
 const order=admin.querySelectorAll('article').map(a=>a.textContent.match(/QA rollback (\w+)/)?.[1]);assert.equal(order[0],'safety_concern');assert.equal(order[1],'active_leak');
 console.log('PASS admin prioritisation',order.join(', '));
 assert.equal(d.board.reduce((n,r)=>n+r.urgent_jobs,0),3);
 assert.equal(board.querySelectorAll('article').filter(c=>c.className==='urgent').length,2);
 for(const card of admin.querySelectorAll('article')){
  const job=d.adminjobs.find(j=>card.textContent.includes(j.issue));
  assert(card.textContent.includes(job.id));
  const copy=card.querySelectorAll('button').find(x=>x.textContent.trim()==='Copy reference');
  ctx.copied=null;copy.fire('click');await delay(0);assert.equal(ctx.copied,job.id);
 }
 console.log('PASS three urgent flags including heating and five matching admin references');
 ctx.mode='eng';ctx.jobs=d.assigned;await run('isOperator=false;engineerId=k.eng;engineerJobs()');
 const engineer=get('#engineer-jobs');assert.match(engineer.textContent,/Planned/);assert(engineer.textContent.includes(leak.issue));assert.equal(engineer.querySelectorAll('article').length,1);
 assert(engineer.textContent.includes(k.active_leak));assert(!engineer.textContent.includes(k.safety_concern));
 const copy=engineer.querySelectorAll('button').find(x=>x.textContent.trim()==='Copy reference');ctx.copied=null;
 copy.fire('click');await delay(0);assert.equal(ctx.copied,k.active_leak);
 ctx.navigator.clipboard.writeText=async()=>{throw Error('denied')};ctx.getSelection=()=>null;
 copy.fire('click');await delay(0);assert.match(copy.textContent,/Select and copy/);assert(engineer.textContent.includes(k.active_leak));
 console.log('PASS assigned engineer reference, clipboard and manual fallback');
 ctx.jobs=d.resolved;await run('customerJobs()');assert.match(company.textContent,/QA only engineer completion/);assert.equal(get('#dashboard-jobs').textContent.trim(),'4');
 console.log('PASS one assigned job, completed evidence on company dashboard, open count decreased');
 ctx.jobs=[...Array.from({length:215},(_,i)=>({...leak,status:'Cancelled',id:crypto.randomUUID(),issue:'closed '+i})),...Array.from({length:160},(_,i)=>({...leak,id:crypto.randomUUID(),issue:'open '+i})),leak];
 await run('customerJobs()');assert.equal(get('#dashboard-jobs').textContent.trim(),'161'); assert(company.textContent.includes(k.active_leak));
 await run('isOperator=true;ownerJobs()');assert(admin.textContent.includes('161 urgent requests need review'));assert(admin.textContent.includes('QA rollback active_leak'));
 console.log('PASS manager and admin keep 161 older open jobs visible after 215 later cancellations');
 ctx.staff=[...Array.from({length:100},(_,i)=>({...leak,status:'Cancelled',id:crypto.randomUUID(),issue:'closed '+i})),...Array.from({length:1060},(_,i)=>({...leak,id:crypto.randomUUID(),issue:'old '+i})),leak];
 await run('refreshReporter()');const history=get('#staff-jobs');assert(history.textContent.includes('Open requests (1061)'));
 assert.equal(history.querySelectorAll('article').length,1161);assert(history.textContent.includes(k.active_leak));
 assert(history.textContent.indexOf(k.active_leak)<history.textContent.indexOf('Recently closed'));
 ctx.sites=[];await run('refreshReporter()');assert(get('#reporter').hidden);assert(!history.textContent.includes(k.active_leak));
 console.log('PASS paged staff history, all 1,061 open requests before 100 closed, cleared when revoked');
})().catch(e=>{console.error(String(e.stack).slice(0,560),get('#message').textContent.slice(0,140));process.exitCode=1})
