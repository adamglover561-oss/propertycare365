"""Offline regression exercises for the Commercial pilot. Requires Python Playwright.
All HTTP requests are intercepted. No database, emails or Stripe calls.
"""
from pathlib import Path
from playwright.sync_api import sync_playwright
import os, base64, json
html=(Path(__file__).resolve().parents[1]/'public/commercial-production-admin/index.html').read_text()
mock="""export function createClient(){return {
 rpc:async (n,v)=>{if(n==='pc360_prod_enrolment_status')return {data:true};
 if(n==='pc360_ss_report_fault_once'){
 const previous=localStorage.getItem('test-reference');
 if(!previous){localStorage.setItem('test-reference',v.p_request);throw Error('Connection dropped after submit');}
 if(previous!==v.p_request)throw Error('Duplicate');
 return {data:previous};
 }return {data:[]};},
 auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange:()=>{},getUser:async()=>({data:{user:{id:'test',email_confirmed_at:'ok'}}})}
}}"""
fixture="""
const testRole=new URLSearchParams(location.search).get('fixture');
const props=[{id:'first',name:'Cottage',postcode:'PL25 1AA',property_type:'rental'},{id:'second',name:'Cottage',postcode:'TR1 1AA',property_type:'rental'}];
verifiedUserId='test';currentProperties=props;members=[{org_id:'test',role:'manager'}];
$('#org').append(new Option('Fictional portfolio','test'));
for(const id of ['login','launch-banner','incoming-estimate','operator','account','engineer','reporter'])$('#'+id).hidden=true;
refreshActivity=async()=>{};customerJobs=async()=>{};loadParkReadiness=async()=>{};refreshReporter=async()=>{};
if(testRole==='records'){
 $('#account').hidden=false;$('#owner-portfolio').hidden=false;customerView('records');
 const inspections=Array.from({length:260},(_,i)=>({id:'inspection'+i,kind:'other',property_id:'second'}));
 const certs=Array.from({length:101},(_,i)=>({id:'doc'+i,inspection_id:'inspection'+(i+159),title:'Record '+(i+1),created_at:'2026-12-12'}));
 client.from=table=>{
  const data=table==='pc360_business_properties'?props:table==='pc360_business_inspections'?inspections:certs;
  return {data,select(){return this},eq(){return this},order(){return this},range(a,b){return {data:data.slice(a,b+1),count:data.length}}};
 };
 client.storage={from:()=>({list:(org,{offset,limit})=>({data:certs.slice(offset,offset+limit).map(c=>({name:c.id+'.pdf'}))})})};
 await portfolio();
}else if(testRole==='manager'){
 $('#account').hidden=false;$('#owner-portfolio').hidden=false;customerView('jobs');$('#job-form').hidden=false;
 fillFaultLocations($('#job-form').elements.property,props);
}else if(testRole==='staff'){
 $('#reporter').hidden=false;$('#account').hidden=false;$('#owner-portfolio').hidden=true;
 fillFaultLocations($('#staff-report').elements.property,props);
}else if(testRole==='admin'){
 $('#operator').hidden=false;isOperator=true;
 showUrgentQueue($('#owner-jobs'),[{status:'New',reported_impact:'active_leak'}]);
 $('#owner-jobs').append(assignmentForm({status:'New'},[],null));
}else if(testRole==='engineer'){
 $('#engineer').hidden=false;engineerId='tech';
 const ticket={id:'one',org_id:'org',issue:'Fictional visit',property_id:'first',status:'Planned',created_at:'2026-12-01',reported_impact:'routine'};
 client.from=table=>({select(){return this},eq(){return this},order(){return this},range(){return {data:[{job_id:'one'}]}},in(){return {data:table==='pc360_business_jobs'?[ticket]:props}},
 update(v){this.value=v;return this},maybeSingle(){Object.assign(ticket,this.value,{completed_at:this.value.status==='Completed'?'2026-12-12':null});return {data:ticket}}});
 const records=[],files=new Map(),originalRpc=client.rpc;
 client.rpc=async(name,p)=>{
  if(name==='pc360_engineer_list_certificates')return {data:records};
  if(name==='pc360_engineer_create_certificate'){
   let record=records.find(r=>r.certificate_id===p.p_request);
   if(!record){record={certificate_id:p.p_request,inspection_id:'inspection',org_id:'org',property_id:'first',storage_path:'org/'+p.p_request+'.pdf',title:p.p_title,kind:p.p_kind,file_sha256:p.p_file_sha256,confirmed_due_date:p.p_due_date,evidence_note:p.p_evidence_note,uploaded_at:null};records.push(record);}
   return {data:[record]};
  }
  if(name==='pc360_engineer_finalize_certificate'){const row=records.find(r=>r.certificate_id===p.p_request);row.uploaded_at='2026-12-13T10:00:00Z';return {data:[{certificate_id:row.certificate_id,uploaded_at:row.uploaded_at}]};}
  return originalRpc(name,p);
 };
 client.storage={from:()=>({list:async prefix=>({data:[...files.keys()].filter(p=>p.startsWith(prefix+'/')).map(p=>({name:p.slice(prefix.length+1)}))}),upload:async(path,file,options)=>{if(options.upsert||files.has(path))return {error:{message:'Cannot replace evidence'}};files.set(path,file);return {data:{path}};},download:async path=>files.has(path)?{data:files.get(path)}:{error:{message:'Missing'}}})};
 await engineerJobs();
}
document.body.dataset.ready='yes';
"""
end=html.index('</script>',html.index('<script type="module">'))
page=html[:end]+fixture+html[end:]
def serve(route):
 url=route.request.url
 if url.startswith('https://esm.sh/'):
  route.fulfill(body=mock,content_type='text/javascript',headers={'Access-Control-Allow-Origin':'*'})
 elif url.startswith('https://propertycare360-commercial.onrender.com/?customer=1'):
  route.fulfill(body=page,content_type='text/html')
 else:route.abort()
def run_one(browser,engine,width,role):
 ctx=browser.new_context(viewport={'width':width,'height':844},is_mobile=width<768,has_touch=width<768,service_workers='block')
 try:
  ctx.route('**/*',serve);t=ctx.new_page();t.set_default_timeout(2600)
  errors=[];t.on('pageerror',lambda e:errors.append(str(e)))
  t.goto('https://propertycare360-commercial.onrender.com/?customer=1&fixture='+role)
  t.locator('body[data-ready=yes]').wait_for()
  def visible(s):t.locator(s).first.wait_for(state='visible')
  def check(s):
   scroll,viewport=t.evaluate('()=>[document.documentElement.scrollWidth,innerWidth]')
   assert scroll<=viewport+1,(s,scroll,viewport)
   assert not errors,errors
  if role in ['manager','staff']:
   form,receipt=('#job-form','#fault-alert-delivery') if role=='manager' else ('#staff-report','#staff-receipt')
   visible(form);check('form')
   assert t.locator(form+' select[name=property]').input_value()==''
   t.locator(form+' select[name=property]').select_option(label='Cottage · TR1 1AA')
   t.locator(form+' textarea[name=issue]').fill('Fictional service test')
   t.locator(form+' select[name=impact]').select_option('active_leak')
   visible(form+' .direct-help');check('urgent')
   t.locator(form+' button').click()
   t.locator(receipt).filter(has_text='Submission not confirmed').wait_for()
   assert 'call your agreed' in t.locator(receipt).inner_text()
   assert t.locator(form+' textarea[name=issue]').input_value()=='Fictional service test'
   check('network')
   t.locator(form+' button').click()
   visible(receipt+' .copy-reference')
   assert 'No visit' in t.locator(receipt).inner_text()
   assert len(t.locator(receipt+' .copy-reference').inner_text())==36
   assert t.locator(form+' textarea[name=issue]').input_value()==''
   check('retry')
  elif role=='records':
   visible('#certificate-list article')
   assert t.locator('#certificate-form select option').count()==261
   assert t.locator('#inspection-form select[name=property]').input_value()==''
   assert t.locator('#staff-invite-form select[name=property]').input_value()==''
   assert 'Cottage · TR1 1AA' in t.locator('#certificate-list').inner_text()
   check('records')
   for _ in range(4):t.get_by_role('button',name='Older certificates').click()
   assert 'Record 101' in t.locator('#certificate-list').inner_text()
   visible('#certificate-list article button')
   check('records-history')
  elif role=='admin':
   visible('#owner-jobs .direct-help');assert 'Arrange attendance directly' in t.locator('#owner-jobs').inner_text();check('unassigned')
  else:
   t.get_by_label('Next status').wait_for(state='visible');check('assigned')
   t.get_by_label('Next status').select_option('In progress')
   t.get_by_role('button',name='Save assigned job update').click()
   t.get_by_label('Next status').select_option('Completed')
   t.locator('#engineer-jobs fieldset select').select_option('follow_up_required')
   t.get_by_label('Customer-visible findings and work carried out',exact=True).fill('Fictional report')
   status_form=t.locator('#engineer-jobs form').filter(has=t.get_by_role('button',name='Save assigned job update'))
   assert not status_form.evaluate('el=>el.checkValidity()')
   t.get_by_label('Follow-up action / limitations',exact=True).fill('Further visit needed')
   t.get_by_role('button',name='Save assigned job update').click()
   t.get_by_text('Follow-up: Further visit needed',exact=True).wait_for();check('completed')
   t.get_by_text('Job photographs',exact=True).click()
   t.get_by_role('button',name='Load private photos',exact=True).click()
   png=t.evaluate('()=>{const c=document.createElement("canvas");c.width=c.height=2;c.getContext("2d").fillRect(0,0,2,2);return c.toDataURL("image/png").split(",")[1];}')
   t.get_by_label('Before work photo',exact=True).set_input_files({'name':'fixture.png','mimeType':'image/png','buffer':base64.b64decode(png)})
   t.get_by_role('button',name='Upload before work photo',exact=True).click()
   t.get_by_text('Private photo recorded.',exact=True).wait_for();check('private-photo')
   t.get_by_text('Certificates and service reports',exact=True).click()
   t.locator('#engineer').get_by_label('Inspection type').select_option('gas_safety')
   t.locator('#engineer').get_by_label('Document title / reference',exact=True).fill('Fictional service report')
   t.locator('#engineer').get_by_label('PDF certificate or service report',exact=True).set_input_files({'name':'fixture.pdf','mimeType':'application/pdf','buffer':b'%PDF-1.4\nFictional service record\n%%EOF'})
   t.get_by_role('button',name='Upload job document',exact=True).click()
   t.get_by_text('Service document recorded for this job and property.',exact=True).wait_for();check('private-pdf')
   t.get_by_role('button',name='Download Fictional service report',exact=True).wait_for(state='visible')
  print('PASS',engine,width,role,flush=True)
 except Exception as exc:
  print('FAIL',engine,width,role,str(exc)[:142],errors,t.locator('body').inner_text()[-235:],flush=True)
  raise
 finally:ctx.close()
with sync_playwright() as pw:
 for engine in os.environ.get('PC360_TEST_BROWSERS','webkit,chromium').split(','):
  target=getattr(pw,engine);b=target.launch(executable_path=os.environ.get(engine.upper()+'_PATH',target.executable_path),args=json.loads(os.environ.get(engine.upper()+'_ARGS','[]')))
  for size in [int(n) for n in os.environ.get('PC360_TEST_WIDTHS','320,390,430,768,1280').split(',')]:
   for role in os.environ.get('PC360_TEST_ROLES','records,manager,staff,admin,engineer').split(','):run_one(b,engine,size,role)
  b.close()

