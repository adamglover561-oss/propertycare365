// Node 22+, jsdom 26. Test the portal's inline module without network access.
const {test}=require('node:test'),assert=require('node:assert/strict');
const {readFileSync}=require('node:fs'),{join}=require('node:path'),{JSDOM}=require('jsdom');
const html=readFileSync(join(__dirname,'../public/commercial-production-admin/index.html'),'utf8');
const code=html.split('<script type="module">')[1].split('</script>')[0];
const sample={v:1,plan:'custom',rows:[[6,0,0,0]],calls:5,service:true,review:false,grouped:false};
const start='?customer=1&checkout=1#estimate='+encodeURIComponent(JSON.stringify(sample));
async function fixture(t,url=start,enabled=true){
 const {window:w}=new JSDOM(html,{url:'https://propertycare360-commercial.onrender.com/'+url,runScripts:'outside-only'});
 t.after(()=>w.close());
 w.HTMLElement.prototype.scrollIntoView=()=>{};
 w.scrollTo=()=>{};
 const $=id=>w.document.getElementById(id);
 const module=code.replace(/await import\('https:\/\/esm\.sh\/[^']+'\)/,'({createClient:()=>window.stub})');
 w.stub={rpc:async name=>({data:name==='pc360_prod_enrolment_status'?enabled:[]}),auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange:()=>{}}};
 const api=await w.eval('(async()=>{'+module+'\nreturn {visitNeedsReview,maintenanceNeedsAttention,guestFlag,boardReviewCounts,parkLocationCard,includeOlderOpen,groupedRead,configureCertificatePanel,loadCertificates,propertyLabel,showUrgentQueue,fillFaultLocations,assignmentForm,engineerJobs,engineer(){engineerId="fictional";},validateIncomingEstimate,parseLocationList,addPropertySearch,refreshReporter,requestNextStep,coordinatedFault,showRequestReceipt,accountEntry,clear,remainingCheckoutRows,needsAppliances,manager(){verifiedUserId="u";members=[{org_id:"site",role:"manager"}];$("#account").hidden=false;$("#org").append(new Option("Site","site"));$("#customer-view-properties").hidden=false;$("#property-form").hidden=false;},batch(n){membershipSaved=true;savedEstimateOrg="site";membershipSelection={v:1,rows:Array.from({length:n},(_,i)=>i%2?[0,1,0,0]:[1,0,0,0]),plan:"custom",calls:0,service:true,review:false,grouped:false};},mockSave(){portfolio=async()=>{};refreshActivity=async()=>{};},busy:()=>busy};})()');
 return {w,$,api};
}
test('Estimate reaches Create account, with working sign-in switch and recovery',async t=>{
 const {$,w}=await fixture(t);assert.equal($('login').hidden,false);assert.equal($('customer-registration').hidden,false);assert.equal($('existing-account').hidden,true);
 assert.match($('incoming-estimate-details').textContent,/1 property · 6 gas.*£79\.99/);
 $('choose-login').click();assert.equal($('customer-registration').hidden,true);assert.equal($('existing-account').hidden,false);
 assert.equal(w.document.activeElement,$('login-form').elements.email);$('choose-register').click();assert.equal(w.document.activeElement,$('signup-form').elements.email);
});
test('Explicit sign-in, registration, closed gate and administrator stay distinct',async t=>{
 for(const [route,open,signup] of [['?customer=1',true,false],['?customer=1&signup=1',true,true],['?customer=1&signup=1',false,false],['',true,false],['?customer=1&signup=1#error=expired',true,false]]){
  const {$}=await fixture(t,route,open);assert.equal($('customer-registration').hidden,!signup);assert.equal($('existing-account').hidden,signup);
 }
});
test('After registration, return to sign in, show confirmation instructions and clear password',async t=>{
 const {$,w}=await fixture(t);w.stub.auth.signUp=async()=>({data:{session:null}});
 const f=$('signup-form');f.elements.email.value='test@example.invalid';f.elements.password.value='fixture_only_1234';f.requestSubmit();
 await new Promise(setImmediate);assert.ok($('customer-registration').hidden);assert.equal($('login-form').elements.email.value,'test@example.invalid');assert.match($('message').textContent,/Check your email/);assert.equal(f.elements.password.value,'');
});
test('Editor distinguishes an empty servicing selection from pay as you go',async t=>{
 const {api}=await fixture(t);assert.ok(api.needsAppliances({...sample,rows:[[0,0,0,0]]}));assert.ok(!api.needsAppliances({...sample,service:false,rows:[[0,0,0,0]]}));assert.ok(!api.needsAppliances(sample));
});
test('Spreadsheet accepts 50 names, catches duplicates, headings and overlong data',async t=>{
 const {api}=await fixture(t);
 assert.equal(api.parseLocationList(Array.from({length:50},(_,i)=>'Plot '+i+'\tPL25 1AA').join('\r\n'),[]).length,50);
 for(const raw of ['','Name\tPostcode','A\tPL25 1AB\n a\tpl251ab','a\tp\textra','a'.repeat(151),Array.from({length:101},(_,i)=>String(i)).join('\n')])assert.throws(()=>api.parseLocationList(raw,[]));
 assert.throws(()=>api.parseLocationList(' A   1 \tpl251ab',[{name:'A 1',postcode:'PL25 1AB'}]));
});
test('List preview never saves, one intentional save advances only one row and sign-out wipes unsaved names',async t=>{
 const {$,w,api}=await fixture(t);api.manager();api.mockSave();let saved=[];
 w.stub.rpc=async (name,p)=>{if(name==='pc360_add_property_with_appliances')saved.push(p);return {data:'new'};};
 $('entry-type').value='caravan';$('entry-text').value='Plot 1\tPL25 1AA\nPlot 2\tPL25 1AB';$('entry-review').click();assert.equal($('entry-preview').children.length,2);$('entry-next').click();
 const f=$('property-form');assert.equal(f.elements.propertyName.value,'Plot 1');assert.equal(saved.length,0);
 f.elements.gasQty.value=6;f.requestSubmit();await new Promise(setImmediate);assert.equal(saved.length,1);assert.equal(saved[0].p_gas,6);assert.equal(saved[0].p_type,'caravan');assert.equal(f.elements.type.value,'caravan');assert.equal(f.elements.propertyName.value,'Plot 2');assert.equal(f.elements.postcode.value,'PL25 1AB');assert.equal(f.elements.gasQty.value,'0');
 api.clear();assert.equal(f.elements.propertyName.value,'');assert.equal($('entry-text').value,'');assert.equal($('entry-preview').children.length,0);
});
test('Unconfirmed saves do not advance or re-submit a list',async t=>{
 const {$,w,api}=await fixture(t);api.manager();api.mockSave();let n=0;
 w.stub.rpc=async()=>{n++;return {error:Error('unavailable')}};
 $('entry-text').value='One\nTwo';$('entry-review').click();$('entry-next').click();$('property-form').requestSubmit();await new Promise(setImmediate);
 assert.equal(n,1);assert.equal($('property-form').elements.propertyName.value,'One');assert.equal($('entry-preview').children.length,2);assert.match($('message').textContent,/not confirmed/);
});
test('Postcode matching ignores spaces and cleared searches reveal all properties',async t=>{
 const {$,w,api}=await fixture(t);api.addPropertySearch([{name:'Plot 1',postcode:'PL25 1AB'},{name:'Block 2',postcode:'PL24 1XX'}]);
 const cards=[1,2].map(()=>{let div=w.document.createElement('div');div.className='pc360-property-card';$('portfolio').append(div);return div;});
 const el=$('portfolio-filter').querySelector('input');el.value='pl251ab';el.oninput();assert.deepEqual(cards.map(x=>x.hidden),[false,true]);el.value='';el.oninput();assert.ok(cards.every(x=>!x.hidden));
});
test('Multiple staff locations require a choice, scoped links match authorised locations only',async t=>{
 for(const [route,value] of [['',''],['#property=b','b'],['#property=other','']]){
  const {$,w,api}=await fixture(t,'?customer=1'+route);w.stub.rpc=async name=>({data:name==='pc360_ss_my_locations'?[{id:'a',name:'A'},{id:'b',name:'B'}]:[{id:'ref-01',property_id:'b',issue:'Tap',status:'New',created_at:'2026-12-12T11:00:00Z'}]});
  await api.refreshReporter();const p=$('staff-report').elements.property;assert.equal(p.value,value);assert.equal(p.checkValidity(),!!value);assert.match($('staff-jobs').textContent,/ref-01/);
 }
});
test('Lost response reuses the same request ID and receipt distinguishes a visit',async t=>{
 const {$,api}=await fixture(t);const refs=[];let stored='',resets=0;
 const submit=()=>api.coordinatedFault('test',{}, {reset:()=>resets++},{locks:{request:(_,fn)=>fn()},storage:{getItem:()=>stored,setItem:(_,v)=>stored=v},uuid:()=>require('node:crypto').randomUUID(),ask:()=>false,notice:()=>{},rpc:async p=>{refs.push(p.p_request);if(refs.length===1)throw Error('offline');return p.p_request}});
 assert.equal(await submit(),null);assert.equal(resets,0);const ref=await submit();assert.equal(ref,refs[0]);assert.equal(resets,1);
 api.showRequestReceipt($('staff-receipt'),ref);assert.ok($('staff-receipt').textContent.includes(ref));assert.match($('staff-receipt').textContent,/No visit/);
});
test('Follow-up work, booked visits and unbooked requests do not share a completion message',async t=>{
 const {api}=await fixture(t);assert.match(api.requestNextStep({status:'New'}),/No visit/);assert.match(api.requestNextStep({status:'Planned',appointment_at:'2026-12-14'}),/appointment time/);
 assert.match(api.requestNextStep({status:'Completed',completion_outcome:'follow_up_required'}),/follow-up/);
});
test('Saved rows with a different mix do not trigger automatic quantity guesses',async t=>{
 const {api}=await fixture(t);assert.equal(api.remainingCheckoutRows([[6,0,0,0]],[[1,0,0,0]]),null);
 assert.equal(JSON.stringify(api.remainingCheckoutRows([[0,1,0,0],[6,0,0,0]],[[6,0,0,0]])),'[[0,1,0,0]]');
});

test('A stale staff link must not choose a different property even with only one available',async t=>{
 const {$,w,api}=await fixture(t,'?customer=1#property=old');w.stub.rpc=async name=>({data:name==='pc360_ss_my_locations'?[{id:'other',name:'Different property'}]:[]});
 await api.refreshReporter();const p=$('staff-report').elements.property;assert.equal(p.value,'');assert.equal(p.checkValidity(),false);
});

test('50 mixed properties need an explicit checked preview, then exactly one save',async t=>{
 const {$,w,api}=await fixture(t);api.manager();api.mockSave();api.batch(50);const calls=[];
 w.stub.rpc=async(name,p)=>{calls.push([name,p]);return {data:50}};
 $('entry-text').value=Array.from({length:50},(_,i)=>'Flat '+(i+1)).join('\n');$('entry-review').click();
 assert.equal($('entry-batch').hidden,false);assert.ok($('entry-save').hidden);assert.match($('entry-preview').children[1].textContent,/LPG/);
 $('entry-save').click();assert.equal(calls.length,0);
 $('entry-agree').click();$('entry-type').value='caravan';$('entry-type').dispatchEvent(new w.Event('change'));assert.ok(!$('entry-agree').checked);
 $('entry-agree').click();$('entry-save').click();$('entry-save').click();await new Promise(setImmediate);
 assert.equal(calls.length,1);assert.equal(calls[0][0],'pc360_register_estimate_locations');assert.equal(calls[0][1].p_locations.length,50);assert.equal(calls[0][1].p_type,'caravan');
 assert.equal($('entry-text').value,'');
});
test('changing a list removes approval and an uncertain result retains the unsaved list',async t=>{
 const {$,w,api}=await fixture(t);api.manager();api.mockSave();api.batch(2);
 let calls=0;w.stub.rpc=async()=>{calls++;throw Error('unavailable')};
 $('entry-text').value='Plot 1\nPlot 2';$('entry-review').click();$('entry-agree').click();$('entry-text').dispatchEvent(new w.Event('input'));$('entry-save').click();assert.equal(calls,0);
 $('entry-review').click();$('entry-agree').click();$('entry-save').click();await new Promise(setImmediate);
 assert.equal(calls,1);assert.equal($('entry-text').value,'Plot 1\nPlot 2');assert.ok($('entry-save').hidden);assert.match($('entry-progress').textContent,/not confirmed/);
});
test('an old grouped link is carried in at the standard rate with explicit review',async t=>{
 const f=await fixture(t,'?customer=1&checkout=1#estimate='+encodeURIComponent(JSON.stringify({...sample,grouped:true,rows:Array.from({length:45},()=>[0,1,0,0]),calls:20})));
 assert.match(f.$('incoming-estimate-details').textContent,/445\.00/);assert.match(f.$('incoming-estimate-review').textContent,/previous provisional/);
});

test('urgent advice appears before submit, after submission and on the operator queue without sending a message', async t=>{
 const {api,$,w}=await fixture(t);const id='400dad8f-6130-45f9-bdcb-3e200b550b3a';
 for(const form of [$('staff-report'),$('job-form')]){
  const sel=form.elements.impact,note=form.querySelector('.direct-help');
  assert.equal(note.hidden,true);sel.value='active_leak';sel.dispatchEvent(new w.Event('change'));
  assert.equal(note.hidden,false);assert.match(note.textContent,/call your agreed maintenance contact/i);
  form.reset();assert.equal(note.hidden,true);
 }
 for(const panel of [$('staff-receipt'),$('fault-alert-delivery')]){
  api.showRequestReceipt(panel,id,'heating_hot_water');
  assert.equal(panel.querySelector('.copy-reference').textContent,id);
  assert.match(panel.textContent,/No visit is booked/);assert.match(panel.textContent,/Do not wait/);
  api.showRequestReceipt(panel,id,'routine');assert.equal(panel.querySelector('.direct-help'),null);
 }
 const list=$('owner-jobs');list.replaceChildren();
 api.showUrgentQueue(list,['New','Completed','Cancelled','In progress'].map(status=>({status,reported_impact:'active_leak'})));
 assert.match(list.textContent,/1 urgent request needs review/);
 const noStaff=api.assignmentForm({status:'New'},[],null);assert.equal(noStaff.querySelector('select').disabled,true);
 assert.match(noStaff.textContent,/Arrange attendance directly/);
});
test('duplicate location names remain distinct and a fault has no silent default',async t=>{
 const {api,$}=await fixture(t);const locations=['PL25','TR1'].map((postcode,i)=>({id:String(i+1),name:'Cottage',postcode}));
 const select=$('job-form').elements.property;api.fillFaultLocations(select,locations);
 assert.equal(select.value,'');assert.equal(select.options[1].textContent,'Cottage · PL25');assert.equal(select.options[2].textContent,'Cottage · TR1');
});
test('record 101 is retrievable after paging and a stale no-inspection message is cleared',async t=>{
 const {api,$,w}=await fixture(t);api.manager();api.mockSave();
 const data=Array.from({length:101},(_,i)=>({id:'doc'+i,inspection_id:'inspection',title:'Record '+(i+1),created_at:'2026-01-01'}));
 const files=data.map(item=>({name:item.id+'.pdf'})).reverse();
 w.stub.from=()=>({select(){return this},eq(){return this},order(){return this},range(a,b){return {data:data.slice(a,b+1),count:data.length}}});
 w.stub.storage={from:()=>({list:(org,{offset,limit})=>({data:files.slice(offset,offset+limit)})})};
 $('certificate-status').textContent='Record an inspection first';
 await api.configureCertificatePanel('site',[{id:'inspection',kind:'other'}]);
 assert.equal($('dashboard-certificates').textContent,'101');assert.equal($('certificate-status').textContent,'');
 assert.equal($('certificate-list').querySelectorAll('article').length,25);
 assert.equal($('certificate-list').querySelector('button').hidden,false);
 for(let page=1;page<=4;page++){
  const older=[...$('certificate-list').querySelectorAll('nav button')].find(x=>x.textContent==='Older certificates');
  assert.ok(older);older.click();await new Promise(setImmediate);
 }
 assert.match($('certificate-list').textContent,/Record 101/);assert.doesNotMatch($('certificate-list').textContent,/Older certificates/);
 $('certificate-list').querySelector('nav button').click();await new Promise(setImmediate);
 assert.match($('certificate-list').textContent,/Record 76/);
 w.stub.storage={from:()=>({list:()=>({error:{message:'unavailable'}})})};await api.loadCertificates('site');
 assert.match($('certificate-list').textContent,/File status unavailable/);
 assert.doesNotMatch($('certificate-list').textContent,/Attach to this record/);
});
test('open work is retained beyond 200 requests without duplicate results or oversized filters',async t=>{
 const {api,w}=await fixture(t);const recent=Array.from({length:200},(_,id)=>({id}));
 const open=Array.from({length:156},(_,n)=>({id:199+n}));const review=[{id:355},{id:356}];let filter=null,batches=[];
 w.stub.from=()=>({review:false,select(){return this},eq(k,v){if(k==='status')this.review=true;else filter=v;return this},or(){return this},in(k,v){if(k==='id'){batches.push(v.length);return {data:v}}return this},order(){return this},range(a,b){return {data:(this.review?review:open).slice(a,b+1)}}});
 await api.includeOlderOpen(recent,'test',()=>true);assert.equal(filter,'test');assert.equal(recent.length,357);
 const results=await api.groupedRead('test','id','id',recent.map(j=>j.id));
 assert.equal(results.data.length,357);assert.deepEqual(batches,[80,80,80,80,37]);
});
test('engineer diary loads an old open visit even after 255 later assignments',async t=>{
 const {api,$,w}=await fixture(t);api.engineer();
 const jobs=Array.from({length:256},(_,i)=>({id:'j'+i,property_id:'site',issue:i===0?'Old open visit':'Closed',created_at:'2026-12-01',status:i===0?'Planned':'Completed'}));
 w.stub.from=table=>({select(){return this},eq(){return this},order(){return this},range(a,b){return {data:jobs.slice(a,b+1).map(j=>({job_id:j.id}))}},in(k,v){assert.ok(v.length<=80);return {data:table==='pc360_business_jobs'?jobs.filter(j=>v.includes(j.id)):[{id:'site',name:'Test cottage'}]}}});
 await api.engineerJobs();assert.match($('engineer-jobs').querySelector('article').textContent,/Old open visit/);assert.equal($('engineer-jobs').querySelectorAll('article').length,201);
});
test('The portal returns to the branded calculator with the original six boilers and five call-outs',async t=>{
 const {w,$}=await fixture(t);
 const base='https://commercial.propertycare360.co.uk/';
 assert.equal(w.document.querySelector('a.pcbrand-logo').href,base);
 const links=[...w.document.querySelectorAll('[data-estimate-link]')];
 assert.ok(links.length>=3);
 for(const link of links){
  const target=new URL(link.href);
  assert.equal(target.origin+target.pathname,base+'pricing.html');
  assert.equal(target.search,'');
  assert.deepEqual(JSON.parse(new URLSearchParams(target.hash.slice(1)).get('estimate')),sample);
 }
 assert.match($('incoming-estimate-details').textContent,/£79\.99/);
 $('clear-incoming-estimate').click();
 for(const link of links)assert.equal(link.href,base+'pricing.html');
});

test('Completed visits without confirmed resolution stay visible',async t=>{
 const {api}=await fixture(t);
 for(const outcome of ['made_safe','follow_up_required','assessment_only',null]){
  const j={status:'Completed',completion_outcome:outcome};assert.equal(api.visitNeedsReview(j),true);assert.equal(api.maintenanceNeedsAttention(j),true);assert.ok(api.guestFlag(j).rank<6);assert.match(api.requestNextStep(j),/follow-up/);
 }
 for(const j of [{status:'Cancelled'},{status:'Completed',completion_outcome:'resolved'}])assert.equal(api.maintenanceNeedsAttention(j),false);
});
test('Board surfaces tenant-scoped review counts and propagates unavailable status',async t=>{
 const {api,w}=await fixture(t);const filters=[];
 w.stub.from=()=>({select(){return this},eq(k,v){filters.push([k,v]);return this},in(k,v){filters.push([k,v]);return this},or(v){filters.push(['or',v]);return this},order(){return this},range(){return {data:[{property_id:'p1'},{property_id:'p1'}]}}});
 const counts=await api.boardReviewCounts('site',['p1','p2'],()=>true);assert.equal(counts.get('p1'),2);assert.equal(counts.get('p2'),undefined);assert.ok(filters.some(([k,v])=>k==='org_id'&&v==='site'));
 const card=api.parkLocationCard({location_name:'Pitch 01',location_type:'caravan',open_jobs:0},2);assert.match(card.textContent,/2 completed visits need resolution review/);assert.match(card.textContent,/may have been addressed separately/);
 w.stub.from=()=>({select(){return this},eq(){return this},in(){return this},or(){return this},order(){return this},range(){return {error:Error('offline')}}});await assert.rejects(api.boardReviewCounts('site',['p1'],()=>true),/unavailable/);
});
