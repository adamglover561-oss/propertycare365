// Node 22+, jsdom 26. Test the portal's inline module without network access.
const {test}=require('node:test'),assert=require('node:assert/strict');
const {readFileSync}=require('node:fs'),{join}=require('node:path'),{JSDOM}=require('jsdom');
const html=readFileSync(join(__dirname,'../public/commercial-production-admin/index.html'),'utf8');
const code=html.split('<script type="module">')[1].split('</script>')[0];
async function fixture(t,url='?customer=1',enabled=true){
 const {window:w}=new JSDOM(html,{url:'https://propertycare360-commercial.onrender.com/'+url,runScripts:'outside-only'});
 t.after(()=>w.close());
 w.HTMLElement.prototype.scrollIntoView=()=>{};
 w.scrollTo=()=>{};
 const $=id=>w.document.getElementById(id);
 const module=code.replace(/await import\('https:\/\/esm\.sh\/[^']+'\)/,'({createClient:()=>window.stub})');
 w.stub={rpc:async name=>({data:name==='pc360_prod_enrolment_status'?enabled:[]}),auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange:()=>{}}};
 const api=await w.eval('(async()=>{'+module+'\nreturn {guestFlag,attachRepairs,visitNeedsReview,maintenanceNeedsAttention,boardReviewCounts,requestNextStep,toLondonIso,customerJobs,engineerJobs,engineer(){engineerId="fictional";},manager(){verifiedUserId="u";members=[{org_id:"site",role:"manager"}];$("#account").hidden=false;$("#org").append(new Option("Site","site"));$("#customer-view-properties").hidden=false;$("#property-form").hidden=false;}};})()');
 return {w,$,api};
}

test('follow-up visibility when an engineer closes an unresolved visit',async t=>{
const {api,$,w}=await fixture(t);api.manager();
const job={id:'old-visit',org_id:'site',property_id:'site7',issue:'Fictional leak requiring return',status:'Completed',created_at:'2026-11-01',completed_at:'2026-12-14',completion_outcome:'follow_up_required',completion_summary:'Internal QA only',completion_follow_up:'Arrange a further visit',reported_impact:'active_leak'};
const recent=Array.from({length:200},(_,id)=>({id:'j'+id,property_id:'site7',issue:'More recent',status:'Cancelled',created_at:'2026-12-12'}));
let dataset=[job];
w.stub.from=table=>({select(){return this},eq(k,v){if(k==='status')this.selected=dataset.filter(z=>z[k]===v);return this},order(){return this},limit(n){return {data:dataset.slice(0,n)}},in(k,v){this.selected=(this.selected||dataset).filter(z=>v.includes(z[k]));return this},range(a,b){return {data:this.selected.slice(a,b+1)}}});
await api.customerJobs();
const first=$('customer-jobs').textContent;
assert.equal($('dashboard-jobs').textContent,'1');assert.doesNotMatch(first,/Closed request/);assert.match(first,/Arrange a further visit/);
dataset=[...recent,job,{...job,id:'another',status:'New',issue:'Old still open',completed_at:null}];await api.customerJobs();
assert.equal($('dashboard-jobs').textContent,'2');assert.match($('customer-jobs').textContent,/Arrange a further visit/);
api.engineer();
w.stub.from=table=>({select(){return this},eq(){return this},order(){return this},range(a,b){return {data:dataset.slice(a,b+1).map(j=>({job_id:j.id}))}},in(k,v){return {data:table==='pc360_business_jobs'?dataset.filter(j=>v.includes(j.id)).map(j=>j.status==='Cancelled'?{...j,created_at:'2026-12-15'}:j):[{id:'site7',name:'Test cottage'}]}}});
await api.engineerJobs();assert.match($('engineer-jobs').textContent,/Arrange a further visit/);assert.match($('engineer-jobs').textContent,/Old still open/);
});
test('London booking time in summer, winter and invalid clock changes',async t=>{
 const {api}=await fixture(t);
 assert.equal(api.toLondonIso('2026-12-15T13:00'),'2026-12-15T13:00:00.000Z');
 assert.equal(api.toLondonIso('2026-06-01T13:00'),'2026-06-01T12:00:00.000Z');
 assert.throws(()=>api.toLondonIso('2026-03-29T01:30'));assert.throws(()=>api.toLondonIso('2026-10-25T01:30'));
});

test('only an active repair link clears a review across views, stale and failed reads stay visible',async t=>{
 const {api,w,$}=await fixture(t);api.manager();
 const visits=['made_safe','assessment_only','follow_up_required'].map((outcome,i)=>({
  id:'visit'+i,org_id:'site',property_id:'building',issue:'Review mock',status:'Completed',created_at:'2026-11-01',
  completed_at:'2026-11-02',completion_outcome:outcome,completion_follow_up:'Original record'
 }));
 const pair={original:'visit1',repair:'later',linked_at:'2026-11-04T12:00:00Z'};
 w.stub.rpc=async n=>({data:n==='pc360_follow_up_links'?[pair]:[]});
 w.stub.from=()=>({select(){return this},eq(){return this},in(){return this},order(){return this},
  limit(){return {data:structuredClone(visits)}},range(){return {data:structuredClone(visits)}}});
 await api.customerJobs();
 assert.equal($('dashboard-jobs').textContent,'2');
 assert.match($('customer-jobs').textContent,/Repair reference later/);
 assert.match($('customer-jobs').textContent,/Original record/);
 assert.equal((await api.boardReviewCounts('site',['building'],()=>true)).get('building'),2);
 const update=structuredClone(visits);
 await api.attachRepairs(update,()=>true);
 assert.equal(update.filter(api.visitNeedsReview).length,2);
 assert.match(api.requestNextStep(update[1]),/later visit resolved/);
 w.stub.rpc=async()=>{throw Error('Network offline')};
 await api.attachRepairs(update,()=>true);
 assert.equal(update.filter(api.visitNeedsReview).length,3);
 await api.customerJobs();assert.equal($('dashboard-jobs').textContent,'3');
 assert.match($('customer-jobs').textContent,/Repair status unavailable/);
 let active=true;
 w.stub.rpc=async()=>{active=false;return {data:[pair]}};
 await api.attachRepairs(update,()=>active);assert.equal(update.filter(api.visitNeedsReview).length,3);
});
