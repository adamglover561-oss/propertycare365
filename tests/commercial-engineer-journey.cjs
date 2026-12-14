// Offline DOM behavior tests. All auth, RPC and Storage operations are replaced by fixtures.
// Run: NODE_PATH=/tmp/pc360-engineer-testdeps/node_modules node tests/commercial-engineer-journey.cjs
const {test}=require('node:test'),assert=require('node:assert/strict');
const {readFileSync}=require('node:fs'),{join}=require('node:path'),{JSDOM}=require('jsdom'),{webcrypto}=require('node:crypto');
const html=readFileSync(join(__dirname,'../public/commercial-production-admin/index.html'),'utf8');
const source=html.split('<script type="module">')[1].split('</script>')[0];
const user='11111111-1111-4111-8111-111111111111',jobId='22222222-2222-4222-8222-222222222222',org='33333333-3333-4333-8333-333333333333',property='44444444-4444-4444-8444-444444444444';
const job={id:jobId,org_id:org,property_id:property,status:'In progress',created_at:'2026-12-13T10:00:00Z',issue:'Fictional assigned visit',reported_impact:'routine'};
const pdf=()=>new File(['%PDF-1.4\nFictional service report\n%%EOF'],'service.pdf',{type:'application/pdf'});
const tick=()=>new Promise(resolve=>setTimeout(resolve,0));
async function fixture(t,route='?customer=1&engineer=1',enrolment=true){
 const {window:w}=new JSDOM(html,{url:'https://propertycare360-commercial.onrender.com/'+route,runScripts:'outside-only'});t.after(()=>w.close());
 w.HTMLElement.prototype.scrollIntoView=()=>{};w.scrollTo=()=>{};w.confirm=()=>true;w.Blob=Blob;w.File=File;
 Object.defineProperty(w.crypto,'subtle',{value:webcrypto.subtle});const revoked=[];let objectId=0;
 w.URL.createObjectURL=()=>`blob:fixture-${++objectId}`;w.URL.revokeObjectURL=url=>revoked.push(url);w.HTMLAnchorElement.prototype.click=function(){};
 const events=[],stored=new Map(),records=new Map();
 const state={operator:false,active:true,verified:true,claim:[],approvals:[],jobs:[{...job}],members:[],failCreate:false,loseCreate:false,failUpload:false,loseUpload:false,failFinalize:false,loseFinalize:false,listFail:false,readFail:false,uploaded:0};
 const userRow=()=>({id:user,email:'engineer@example.invalid',email_confirmed_at:state.verified?'confirmed':null});
 const client={
  auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange:()=>{},getUser:async()=>({data:{user:userRow()}}),signOut:async()=>{events.push(['signout']);return {};}},
  rpc:async(name,args)=>{
   events.push(['rpc',name,args]);
   if(name==='pc360_prod_enrolment_status')return {data:enrolment};
   if(name==='pc360_claim_engineer_access'){if(state.claim.length)state.active=true;return {data:state.claim};}
   if(name==='pc360_operator_list_engineers')return {data:state.approvals};
   if(name==='pc360_operator_set_engineer'){if(state.accessFailure)return {error:Error('lost response')};const row={email:args.p_email,user_id:state.existingUser?user:null,display_name:args.p_display_name,active:args.p_active,claimed:!!state.existingUser};state.approvals=[row];return {data:[row]};}
   if(name==='pc360_engineer_list_certificates'){if(state.listFail)return {error:Error('offline')};return {data:[...records.values()]};}
   if(name==='pc360_engineer_create_certificate'){
    if(state.deferCreate)await state.deferCreate;
    if(state.failCreate||!state.active)return {error:Error('denied')};
    let row=records.get(args.p_request);
    if(!row){row={certificate_id:args.p_request,inspection_id:'inspection',org_id:org,property_id:property,storage_path:org+'/'+args.p_request+'.pdf',title:args.p_title,kind:args.p_kind,confirmed_due_date:args.p_due_date,evidence_note:args.p_evidence_note,file_sha256:args.p_file_sha256,created_at:'2026-12-13T10:00:00Z',uploaded_at:null};records.set(args.p_request,row);}
    if(state.loseCreate){state.loseCreate=false;throw Error('connection lost after commit');}return {data:[{...row}]};
   }
   if(name==='pc360_engineer_finalize_certificate'){
    if(state.failFinalize||!state.active)return {error:Error('denied')};
    const row=records.get(args.p_request);if(!stored.has(row.storage_path))return {error:Error('missing object')};row.uploaded_at='2026-12-13T10:01:00Z';
    if(state.loseFinalize){state.loseFinalize=false;throw Error('connection lost after finalize');}return {data:[{certificate_id:row.certificate_id,uploaded_at:row.uploaded_at}]};
   }
   return {data:[]};
  },
  from:table=>{const query={filters:[],operation:null};const builder={select(){return this;},eq(k,v){query.filters.push([k,v]);return this;},order(){return this;},range(){return Promise.resolve({data:[{job_id:jobId}]});},in(){return Promise.resolve({data:table==='pc360_business_jobs'?state.jobs:table==='pc360_business_orgs'?[{id:org,name:'Customer business'}]:[{id:property,name:'Assigned lodge',postcode:'PL25 1AA'}]});},maybeSingle:async()=>{
    events.push(['read',table,query.filters]);if(table==='pc360_business_operators')return {data:state.operator?{user_id:user}:null};if(table==='pc360_business_engineers')return {data:state.active?{user_id:user}:null};return {data:null};
   },then(resolve,reject){return Promise.resolve({data:table==='pc360_business_members'?state.members:[]}).then(resolve,reject);}};return builder;},
  storage:{from:bucket=>({
   list:async prefix=>{events.push(['list',bucket,prefix]);return {data:[...stored.keys()].filter(x=>x.startsWith(prefix+'/')).map(x=>({name:x.slice(prefix.length+1)}))};},
   upload:async(path,file,options)=>{events.push(['upload',bucket,path,options]);if(state.deferUpload)await state.deferUpload;if(state.failUpload||!state.active)return {error:Error('denied')};if(stored.has(path))return {error:Error('already exists')};stored.set(path,file);state.uploaded++;if(state.loseUpload){state.loseUpload=false;throw Error('upload response lost');}return {data:{path}};},
   download:async path=>{events.push(['download',bucket,path]);if(state.deferDownload)await state.deferDownload;return state.readFail||!state.active||!stored.has(path)?{error:Error('denied')}:{data:stored.get(path)};}
  })}
 };
 w.stub=client;
 const module=source.replace(/await import\('https:\/\/esm\.sh\/[^']+'\)/,'({createClient:()=>window.stub})');
 const api=await w.eval('(async()=>{'+module+`\nreturn {account,showEngineer,showOperator,engineerJobs,engineerPhotoPanel,engineerCertificatePanel,engineerCertificateRequest,evidenceSha256,loadEngineerManagement,saveEngineerAccess,assignmentDashboard,assignmentForm,assignmentDelivery,assignmentDeliveryLabel,clear,accountEntry,releaseEngineerFiles,
 seed(operator=false){verifiedUserId='${user}';engineerId='${user}';isOperator=operator;assignmentSupport=true;members=[];for(const id of ['login','account','operator','engineer'])$('#'+id).hidden=true;$('#engineer').hidden=false;},
 admin(){verifiedUserId='${user}';isOperator=true;engineerId='${user}';$('#operator').hidden=false;$('#engineer').hidden=true;},
 noEngineer(){engineerId=null;},setUser(id){verifiedUserId=id;},setRevision(){viewRevision++;},busy:()=>busy,
 quiet(){ownerJobs=async()=>{window.ownerLoads=(window.ownerLoads||0)+1;};refreshActivity=async()=>{};},
 quietCustomer(){portfolio=async()=>{window.businessLoads=(window.businessLoads||0)+1;};loadMembershipDraft=async()=>{};refreshReporter=async()=>[];},
 fakePhoto(){cleanPhoto=async()=>new Blob(['clean jpeg'],{type:'image/jpeg'});}
 };})()`);
 api.quiet();events.length=0;
 const $=id=>w.document.getElementById(id);
 async function idle(){for(let n=0;n<80&&api.busy();n++)await tick();assert.equal(api.busy(),false,'Operation should settle');}
 function certificate(j=job){api.seed();const panel=api.engineerCertificatePanel(j);$('engineer-jobs').append(panel);panel.open=true;return panel;}
 function choose(panel,file=pdf()){const form=panel.querySelector('form');form.elements.pdf.required=false;/* jsdom does not connect a fixture FileList to native validity. PDF validation still runs. */form.elements.kind.value='gas_safety';form.elements.title.value='Fictional gas safety record';Object.defineProperty(form.elements.pdf,'files',{configurable:true,value:[file]});return form;}
 async function submit(form){form.requestSubmit();await idle();}
 return {w,$,api,state,events,stored,records,client,revoked,idle,certificate,choose,submit};
}

test('approved engineer entry offers registration even when customer enrolment is closed',async t=>{
 const {$}=await fixture(t,'?customer=1&engineer=1&signup=1',false);assert.equal($('customer-registration').hidden,false);assert.match($('registration-help').textContent,/Registration alone does not grant engineer access/);assert.equal($('portal-title').textContent,'Engineer portal');
});
test('engineer signup confirmation retains the engineer route',async t=>{
 const {$,client,idle}=await fixture(t,'?customer=1&engineer=1&signup=1',false);let signup;client.auth.signUp=async v=>(signup=v,{data:{session:null}});const f=$('signup-form');f.elements.email.value='engineer@example.invalid';f.elements.password.value='A-fixture-password-12';f.requestSubmit();await idle();assert.equal(signup.options.emailRedirectTo,'https://propertycare360-commercial.onrender.com/?customer=1&engineer=1');
});
test('account claims approved verified email before checking active engineer role',async t=>{
 const {api,state,events,$}=await fixture(t);state.active=false;state.claim=[{user_id:user,active:true,display_name:'Approved engineer'}];await api.account();const claim=events.findIndex(x=>x[1]==='pc360_claim_engineer_access'),role=events.findIndex(x=>x[1]==='pc360_business_engineers');assert.ok(claim>=0&&role>claim);assert.ok(events[role][2].some(([k,v])=>k==='active'&&v===true));assert.equal($('engineer').hidden,false);assert.match($('engineer-jobs').textContent,/Assigned lodge/);
});
test('unverified email cannot claim or access assigned jobs',async t=>{
 const {api,state,events}=await fixture(t);state.verified=false;await assert.rejects(api.account(),/Verified account required/);assert.ok(!events.some(x=>x[1]==='pc360_claim_engineer_access'));assert.ok(!events.some(x=>x[1]==='pc360_business_job_assignments'));
});
test('revoked engineer receives no business setup escape on the engineer route',async t=>{
 const {api,state,$}=await fixture(t);state.active=false;await api.account();assert.equal($('engineer').hidden,true);assert.equal($('new-owner').hidden,true);assert.match($('message').textContent,/does not have active engineer access/);
});
test('dual operator engineer has a working explicit diary and administration switch',async t=>{
 const {api,state,$,idle,w}=await fixture(t,'');state.operator=true;await api.account();assert.equal($('operator').hidden,false);assert.equal($('admin-engineer').hidden,false);$('admin-engineer').click();await idle();assert.equal($('engineer').hidden,false);assert.equal($('operator').hidden,true);assert.equal($('back-engineer').textContent,'Return to administration');$('back-engineer').click();await idle();assert.equal($('operator').hidden,false);assert.equal($('engineer').hidden,true);assert.ok(w.ownerLoads>=2);
});
test('operator account still cannot retain a customer session by opening engineer link',async t=>{
 const {api,state,$,events}=await fixture(t);state.operator=true;await api.account();assert.ok(events.some(x=>x[0]==='signout'));assert.equal($('operator').hidden,true);assert.equal($('engineer').hidden,true);assert.match($('message').textContent,/separate administrator sign-in/);
});
test('operator approval submits normalized email, never an arbitrary user ID, and shows pending verification',async t=>{
 const {api,$,events}=await fixture(t,'');api.admin();await api.saveEngineerAccess(' New.Engineer@Example.Invalid ','New engineer',true);const call=events.find(x=>x[1]==='pc360_operator_set_engineer');assert.deepEqual(JSON.parse(JSON.stringify(call[2])),{p_email:'new.engineer@example.invalid',p_display_name:'New engineer',p_active:true});assert.match($('engineer-access-list').textContent,/awaiting verified sign-in/);assert.match($('engineer-access-message').textContent,/Share the setup link/);
});
test('revoke and reactivate preserve engineer record and update own diary switch',async t=>{
 const {api,state,$}=await fixture(t,'');api.admin();state.existingUser=true;await api.saveEngineerAccess('engineer@example.invalid','Engineer',false);assert.equal(state.approvals.length,1);assert.equal(state.approvals[0].active,false);assert.equal($('admin-engineer').hidden,true);assert.match($('engineer-access-list').textContent,/Access revoked/);await api.saveEngineerAccess('engineer@example.invalid','Engineer',true);assert.equal(state.approvals[0].active,true);assert.equal($('admin-engineer').hidden,false);
});
test('unconfirmed access change preserves entered email and never says it was saved',async t=>{
 const {api,state,$}=await fixture(t,'');api.admin();state.accessFailure=true;const f=$('engineer-access-form');f.elements.email.value='pending@example.invalid';f.elements.displayName.value='Pending';await api.saveEngineerAccess(f.elements.email.value,f.elements.displayName.value,true);assert.equal(f.elements.email.value,'pending@example.invalid');assert.match($('engineer-access-message').textContent,/not confirmed/);assert.ok(!/saved/i.test($('engineer-access-message').textContent));
});
test('nonoperator cannot mutate engineer access through the UI handler',async t=>{
 const {api,events}=await fixture(t);api.seed();await api.saveEngineerAccess('any@example.invalid','Any',true);assert.ok(!events.some(x=>x[1]==='pc360_operator_set_engineer'));
});
test('job certificate creates scoped inspection, uses private append-only path and finalizes before success',async t=>{
 const f=await fixture(t);const panel=f.certificate();const form=f.choose(panel);form.elements.due.value='2027-12-13';form.elements.evidence.value='Report reference';await f.submit(form);const create=f.events.find(x=>x[1]==='pc360_engineer_create_certificate');assert.equal(create[2].p_job,jobId);assert.equal(create[2].p_org,undefined);assert.equal(create[2].p_property,undefined);assert.match(create[2].p_file_sha256,/^[a-f0-9]{64}$/);const upload=f.events.find(x=>x[0]==='upload');assert.equal(upload[1],'pc360-business-certificates');assert.equal(upload[2],org+'/'+create[2].p_request+'.pdf');assert.equal(upload[3].upsert,false);assert.ok(f.events.findIndex(x=>x[1]==='pc360_engineer_finalize_certificate')>f.events.indexOf(upload));assert.match(panel.textContent,/Service document recorded/);assert.equal(f.records.size,1);
});
test('lost create response reuses one certificate and inspection on explicit retry',async t=>{
 const f=await fixture(t);f.state.loseCreate=true;const panel=f.certificate(),form=f.choose(panel);await f.submit(form);assert.match(panel.textContent,/record was not confirmed/);assert.equal(f.records.size,1);assert.equal(f.state.uploaded,0);assert.equal(form.elements.title.value,'Fictional gas safety record');await f.submit(form);const creates=f.events.filter(x=>x[1]==='pc360_engineer_create_certificate');assert.equal(creates.length,2);assert.equal(creates[0][2].p_request,creates[1][2].p_request);assert.equal(f.records.size,1);assert.equal(f.state.uploaded,1);assert.match(panel.textContent,/Service document recorded/);
});
test('lost upload response verifies identical stored bytes and finalizes without another upload',async t=>{
 const f=await fixture(t);f.state.loseUpload=true;const panel=f.certificate(),form=f.choose(panel);await f.submit(form);assert.equal(f.state.uploaded,1);assert.ok(f.events.some(x=>x[0]==='download'));assert.match(panel.textContent,/Service document recorded/);assert.ok([...f.records.values()][0].uploaded_at);
});
test('lost finalize response is recovered by re-reading confirmed records',async t=>{
 const f=await fixture(t);f.state.loseFinalize=true;const panel=f.certificate();await f.submit(f.choose(panel));assert.equal(f.records.size,1);assert.equal(f.state.uploaded,1);assert.match(panel.textContent,/Service document recorded/);
});
test('unconfirmed finalization retains PDF and details for safe retry',async t=>{
 const f=await fixture(t);f.state.failFinalize=true;const panel=f.certificate(),form=f.choose(panel);await f.submit(form);assert.equal(f.state.uploaded,1);assert.match(panel.textContent,/final confirmation was not received/);assert.equal(form.elements.title.value,'Fictional gas safety record');f.state.failFinalize=false;await f.submit(form);assert.equal(f.records.size,1);assert.equal(f.state.uploaded,1);assert.match(panel.textContent,/Service document recorded/);
});
test('same document across a recreated view produces the same request with no duplicate upload',async t=>{
 const f=await fixture(t);let panel=f.certificate();await f.submit(f.choose(panel));panel.remove();panel=f.certificate();await f.submit(f.choose(panel));assert.equal(f.records.size,1);assert.equal(f.state.uploaded,1);assert.match(panel.textContent,/already recorded/);
});
test('stored PDF conflict is never replaced or finalized',async t=>{
 const f=await fixture(t);f.state.loseCreate=true;const panel=f.certificate(),form=f.choose(panel);await f.submit(form);const row=[...f.records.values()][0];f.stored.set(row.storage_path,new File(['%PDF-1.4\nDifferent bytes'],'other.pdf'));await f.submit(form);assert.match(panel.textContent,/stored PDF differs/);assert.ok(!f.events.some(x=>x[1]==='pc360_engineer_finalize_certificate'));assert.equal(f.state.uploaded,0);assert.equal(row.uploaded_at,null);
});
test('pending record can resume after reload with exact original metadata and rejects a different file',async t=>{
 const f=await fixture(t);f.state.failUpload=true;let panel=f.certificate(),form=f.choose(panel);form.elements.due.value='2027-12-13';form.elements.evidence.value='Original evidence';await f.submit(form);panel.remove();panel=f.certificate();[...panel.querySelectorAll('button')].find(x=>x.textContent==='Load service records').click();await f.idle();[...panel.querySelectorAll('button')].find(x=>x.textContent.startsWith('Resume ')).click();form=panel.querySelector('form');form.elements.pdf.required=false;assert.equal(form.elements.due.value,'2027-12-13');assert.equal(form.elements.evidence.value,'Original evidence');assert.equal(form.elements.kind.disabled,true);Object.defineProperty(form.elements.pdf,'files',{configurable:true,value:[new File(['%PDF-1.4\nWrong file'],'wrong.pdf')]});await f.submit(form);assert.match(panel.textContent,/A different document cannot replace it/);assert.equal(f.events.filter(x=>x[1]==='pc360_engineer_create_certificate').length,1);f.state.failUpload=false;Object.defineProperty(form.elements.pdf,'files',{configurable:true,value:[pdf()]});await f.submit(form);assert.equal(f.records.size,1);assert.match(panel.textContent,/Service document recorded/);
});
test('invalid PDF and unsupported due date input cannot create a server record',async t=>{
 const f=await fixture(t);const panel=f.certificate(),form=f.choose(panel,new File(['not pdf'],'bad.pdf'));await f.submit(form);assert.match(panel.textContent,/not recognised as a PDF/);assert.equal(f.records.size,0);Object.defineProperty(form.elements.pdf,'files',{configurable:true,value:[pdf()]});form.elements.due.value='2027-12-13';form.elements.evidence.value='';await f.submit(form);assert.match(panel.textContent,/evidence for any due date/);assert.equal(f.records.size,0);
});
test('a stale account while create is pending cannot upload or finalize its PDF',async t=>{
 const f=await fixture(t);let resume;f.state.deferCreate=new Promise(resolve=>resume=resolve);const panel=f.certificate(),form=f.choose(panel);form.requestSubmit();for(let n=0;n<20&&!f.events.some(x=>x[1]==='pc360_engineer_create_certificate');n++)await tick();assert.ok(f.api.busy());f.api.clear();resume();await f.idle();assert.ok(!f.events.some(x=>x[0]==='upload'));assert.ok(!f.events.some(x=>x[1]==='pc360_engineer_finalize_certificate'));assert.equal(f.$('engineer-jobs').textContent,'');
});
test('revoked assignment cannot finalize after a stored upload',async t=>{
 const f=await fixture(t);let resume;f.state.deferUpload=new Promise(resolve=>resume=resolve);const panel=f.certificate(),form=f.choose(panel);form.requestSubmit();for(let n=0;n<20&&!f.events.some(x=>x[0]==='upload');n++)await tick();f.state.active=false;resume();await f.idle();assert.ok(!f.events.some(x=>x[1]==='pc360_engineer_finalize_certificate'));assert.match(panel.textContent,/upload was not confirmed/);
});
test('cancelled job exposes only read actions; completed assigned job still accepts evidence',async t=>{
 const f=await fixture(t);let panel=f.certificate({...job,status:'Cancelled'});assert.equal(panel.querySelector('form'),null);panel.remove();panel=f.certificate({...job,status:'Completed'});assert.ok(panel.querySelector('form'));await f.submit(f.choose(panel));assert.match(panel.textContent,/Service document recorded/);
});
test('private engineer photos offer before and after only and never overwrite stored evidence',async t=>{
 const f=await fixture(t);f.api.seed();f.api.fakePhoto();const panel=f.api.engineerPhotoPanel({...job,status:'Completed'});f.$('engineer-jobs').append(panel);panel.open=true;panel.querySelector('button').click();await f.idle();assert.equal(panel.querySelectorAll('form').length,2);assert.ok(![...panel.querySelectorAll('form')].some(x=>x.textContent.includes('Reported fault')));const form=panel.querySelector('form');form.querySelector('input').required=false;Object.defineProperty(form.querySelector('input'),'files',{value:[new File(['image'],'before.jpg',{type:'image/jpeg'})]});form.requestSubmit();await f.idle();const upload=f.events.find(x=>x[0]==='upload');assert.equal(upload[1],'pc360-commercial-photos');assert.equal(upload[2],jobId+'/before.jpg');assert.equal(upload[3].upsert,false);assert.equal(panel.querySelectorAll('form').length,1);assert.match(panel.textContent,/Private photo recorded/);
});
test('photo upload failure never claims a save and requests inspection before retry',async t=>{
 const f=await fixture(t);f.api.seed();f.api.fakePhoto();f.state.failUpload=true;const panel=f.api.engineerPhotoPanel(job);f.$('engineer-jobs').append(panel);panel.open=true;panel.querySelector('button').click();await f.idle();const form=panel.querySelector('form');form.querySelector('input').required=false;Object.defineProperty(form.querySelector('input'),'files',{value:[new File(['image'],'before.jpg',{type:'image/jpeg'})]});form.requestSubmit();await f.idle();assert.match(panel.textContent,/Photo upload was not confirmed/);assert.equal(f.stored.size,0);
});

test('per-assignment delivery states never equate provider acceptance with delivery or attendance',async t=>{
 const {api}=await fixture(t);const assignment={assignment_id:'current'};
 const messages={queued:/queued/,processing:/being sent/,provider_accepted:/accepted for delivery.*not confirmed/,provider_rejected:/rejected.*Contact/,provider_unknown:/outcome unknown/,sender_unconfigured:/not configured/,cancelled:/cancelled/,not_queued:/No assignment email was queued/};
 for(const [state,pattern] of Object.entries(messages))assert.match(api.assignmentDeliveryLabel(assignment,{assignment_id:'current',state}),pattern);
 assert.match(api.assignmentDeliveryLabel(assignment,{assignment_id:'old',state:'provider_accepted'}),/status unavailable/);
 assert.match(api.assignmentDeliveryLabel(null,null),/No engineer is assigned/);
});
test('notification status batches large queues and a failed getter does not invent a delivery state',async t=>{
 const {api,client}=await fixture(t);const calls=[];client.rpc=async(name,p)=>{calls.push({name,p});return {data:p.p_jobs.map(job_id=>({job_id,assignment_id:job_id,state:'queued'}))};};
 const ids=Array.from({length:451},(_,i)=>String(i));const rows=await api.assignmentDelivery(ids);assert.equal(rows.length,451);assert.deepEqual(calls.map(x=>x.p.p_jobs.length),[200,200,51]);client.rpc=async()=>({error:Error('offline')});assert.equal(await api.assignmentDelivery(ids),null);
});
test('assignment result arriving after sign-out cannot overwrite a new account or refresh its job list',async t=>{
 const f=await fixture(t,'');f.api.admin();let finish;const pending=new Promise(resolve=>finish=resolve),writes=[];
 f.client.from=()=>({update(value){writes.push(value);return this;},eq(){return this;},select(){return this;},maybeSingle(){return pending;}});
 const form=f.api.assignmentForm(job,[{user_id:'old',display_name:'Old engineer'},{user_id:user,display_name:'Approved engineer'}],{engineer_user_id:'old',assignment_id:'old-generation'});f.$('owner-jobs').append(form);form.querySelector('select').value=user;form.requestSubmit();assert.equal(writes.length,1);f.api.clear();f.$('message').textContent='New account screen';finish({data:{job_id:jobId}});await f.idle();assert.equal(f.$('message').textContent,'New account screen');assert.equal(f.w.ownerLoads,undefined);
});
test('an unexpected certificate destination cannot receive a file upload',async t=>{
 const f=await fixture(t);const rpc=f.client.rpc;f.client.rpc=async(name,p)=>{const response=await rpc(name,p);if(name==='pc360_engineer_create_certificate')response.data[0].property_id='foreign-property';return response;};const panel=f.certificate();await f.submit(f.choose(panel));assert.match(panel.textContent,/destination could not be confirmed/);assert.ok(!f.events.some(x=>x[0]==='upload'));
});
test('a private document download that finishes after leaving the diary never opens a file',async t=>{
 const f=await fixture(t);const panel=f.certificate();await f.submit(f.choose(panel));let finish,opened=0;f.state.deferDownload=new Promise(resolve=>finish=resolve);f.w.URL.createObjectURL=()=>{opened++;return 'blob:must-not-open';};[...panel.querySelectorAll('button')].find(x=>x.textContent.startsWith('Download ')).click();assert.ok(f.api.busy());f.api.clear();finish();await f.idle();assert.equal(opened,0);assert.equal(f.$('engineer-jobs').textContent,'');
});

test('engineer who also manages a business can return from a direct diary link to the correct business',async t=>{
 const f=await fixture(t);f.state.members=[{org_id:org,role:'manager'}];f.api.quietCustomer();await f.api.account();assert.equal(f.$('engineer').hidden,false);assert.equal(f.$('back-engineer').hidden,false);f.$('back-engineer').click();await f.idle();assert.equal(f.$('engineer').hidden,true);assert.equal(f.$('account').hidden,false);assert.equal(f.$('org').value,org);assert.equal(f.w.businessLoads,1);
});

test('revoked engineer remains visibly assigned until operator explicitly removes the assignment',async t=>{
 const f=await fixture(t,'');f.api.admin();let removed=false;f.client.from=()=>({delete(){removed=true;return this;},eq(){return this;},select(){return this;},maybeSingle:async()=>({data:{job_id:jobId}})});
 const form=f.api.assignmentForm(job,[],{engineer_user_id:'revoked-engineer',assignment_id:'previous'});f.$('owner-jobs').append(form);const select=form.querySelector('select');assert.equal(select.value,'revoked-engineer');assert.match(form.textContent,/Previously assigned engineer.*access unavailable/);assert.equal(removed,false);assert.equal(select.disabled,false);select.value='';form.requestSubmit();await f.idle();assert.equal(removed,true);assert.match(f.$('message').textContent,/assignment removed/);
});
