"""Offline Commercial browser test using an instrumented portal and the published guest client.
Provide GUEST_PAGE as the commercial-website branch's public/commercial-website/guest/index.html.
External network is blocked. Database enforcement is independently checked by large-software.sql.
"""
from pathlib import Path
from playwright.sync_api import sync_playwright
import os,math,json
base=Path(__file__).resolve().parents[1]
html=(base/'public/commercial-production-admin/index.html').read_text()
guest=Path(os.environ.get('GUEST_PAGE',base/'public/commercial-website/guest/index.html')).read_text()
portal='https://propertycare360-commercial.onrender.com/'
guesturl='https://commercial.propertycare360.co.uk/guest/'
token='9d6289b1-911f-478a-86ab-5ab638188888'
mock="""export function createClient(){return {
 rpc:async n=>({data:n==='pc360_prod_enrolment_status'?true:[]}),
 auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange:()=>{},getUser:async()=>({data:{user:{id:'test',email_confirmed_at:'ok'}}})}
}}"""
fixture=r"""
const testParams=new URLSearchParams(location.search);
const size=+testParams.get('n'),problem=testParams.get('problem');
const rows=window.testRows=[],sites=window.testSites=[],calls=window.testCalls=[];
const ranges=window.testRanges=[];
const saved=[{id:'test',issue:'Dripping tap',impact:'routine',ref:'B12C4321',unit:'Lodge '+size,site:'Test Park',state:'new',created:new Date().toISOString()}];
window.saved=saved;
client.from=table=>({select(){return this},eq(){return this},order(){return this},
 maybeSingle(){return {data:null}},
 range(a,b){ranges.push([a,b]);const data=rows.slice(a,b+1);
  if(a===250&&problem==='short')data.pop();
  if(a===250&&problem==='duplicate')data[0]=rows[0];
  return {data,count:rows.length+(problem==='changed'&&a===250?1:0)}}
});
client.rpc=async(name,args)=>{
 calls.push(name);
 if(name==='pc360_software_status')return {data:{software_only:true,paid:!!rows.length,covered_properties:rows.map(r=>r.id),
   ...(size>100?{agreement_units:size,agreement_active:problem!=='expired'}:{})}};
 if(name==='pc360_large_software_register'){
  if(size!==args.p_locations.length||size<=100)throw Error('Bad register');
  rows.push(...args.p_locations.map((v,k)=>({...v,id:'p-'+(k+1)})));
  return {data:rows.length};
 }
 if(name==='pc360_guest_manager'){
  const {op,b}=args;calls.push(op);
  if(op==='count')return {data:0};
  if(op==='inbox')return {data:saved.filter(row=>['new','internal'].includes(row.state)===b.open).slice(b.offset,b.offset+50)};
  if(op==='sites')return {data:sites};
  if(op==='save'){
   sites.push({...b,token:'9d6289b1-911f-478a-86ab-5ab638188888',mine:true,active:true,ready:true,id:'site1'});
   return {data:'site1'};
  }
  if(['internal','resolved'].includes(op)&&b.previous===saved[0].state){saved[0].state=op;return {data:{state:op}}}
 }
 if(name==='pc360_portfolio_inbox')return {data:{pending:args.p_done?0:1,rows:args.p_done?[]:
 [{id:'deafbeef-aaaa',business:'<Synthetic park>',contact:'Test',email:'test@example.invalid',properties:2000,sites:2,product:'uk',source:'youtube',received:new Date().toISOString()}]}};
 throw Error('Unexpected RPC '+name);
};
$('#login').hidden=true;$('#launch-banner').hidden=true;
verifiedUserId='test';
if(adminMode){
 isOperator=true;$('#operator').hidden=false;await loadEnquiries();
}else{
 if(problem)rows.push(...Array.from({length:size},(_,i)=>({name:'Lodge '+(i+1),id:'p-'+(i+1),postcode:''})));
 members=[{org_id:'test',role:'manager'}];
 $('#org').append(new Option('Fictional portfolio','test'));
 $('#account').hidden=false;$('#owner-portfolio').hidden=false;
 refreshActivity=async()=>{};customerJobs=async()=>{};
 await openUK();
}
document.body.dataset.ready='yes';
"""
end=html.index('</script>',html.index('<script type="module">'))
testpage=html[:end]+fixture+html[end:]
def exercise(browser,width,n,problem='',admin=False):
 ctx=browser.new_context(viewport={'width':width,'height':840},service_workers='block')
 errors=[];submits=[];unknown=[]
 def serve(r):
  url=r.request.url
  if url.startswith(portal+'?'):return r.fulfill(body=testpage,content_type='text/html')
  if url.startswith('https://esm.sh/'):return r.fulfill(body=mock,content_type='text/javascript',headers={'Access-Control-Allow-Origin':'*'})
  if url.startswith(guesturl):return r.fulfill(body=guest,content_type='text/html')
  if url.endswith('/pc360_guest_directory'):
   assert r.request.post_data_json['t']==token
   return r.fulfill(json={'name':'Test Park','units':[{'id':'unit-'+str(k),'name':'Lodge '+str(k)} for k in range(1,n+1)]},headers={'Access-Control-Allow-Origin':'*'})
  if url.endswith('/pc360-commercial-guest'):
   submits.append(r.request.post_data_json)
   return r.fulfill(json={'ref':'B12C4321'},headers={'Access-Control-Allow-Origin':'*'})
  if r.request.method!='GET':unknown.append(url.split('?')[0])
  r.abort()
 ctx.route('**/*',serve)
 t=ctx.new_page();t.set_default_timeout(4200);t.on('pageerror',lambda e:errors.append(str(e)))
 loc=t.locator
 def click(k):loc('dialog [data-go="'+k+'"]:visible').first.click()
 def fits():
  assert t.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
  assert not errors and not unknown,(errors,unknown)
 try:
  t.goto(portal+'?'+('' if admin else 'customer=1&')+f'n={n}&problem={problem}')
  loc('body[data-ready=yes]').wait_for()
  if admin:
   loc('#lead-total').click()
   loc('#lead-list').filter(has_text='test@example.invalid').wait_for()
   assert '<Synthetic park>' in loc('#lead-list').inner_text() and not loc('#lead-list synthetic').count()
   t.get_by_role('button',name='Mark handled').click()
   loc('#lead-total').filter(has_text='0 to follow up').wait_for()
   fits();print('PASS private inbox',width);return
  assert loc('#portfolio-leads').is_hidden()
  if problem:
   if problem=='expired':assert 'paused' in loc('#uk-inbox').inner_text()
   else:assert 'checked' in loc('#uk-feedback').inner_text() and loc('#guest-open').is_hidden()
   assert loc('#billing-review').is_hidden()
   print('PASS fail closed',problem);return
  if n<=100:
   assert loc('#uk-qty').get_attribute('max')=='100'
   loc('#uk-qty').fill('100')
   assert '£79.00' in loc('#uk-preview').inner_text()
   loc('#uk-qty').fill('101');assert not loc('#uk-sites').evaluate('el=>el.checkValidity()')
   print('PASS customer 100 boundary');return
  assert loc('#uk-qty').input_value()==str(n) and loc('#uk-qty').evaluate('el=>el.readOnly')
  assert loc('#billing-review').is_hidden()
  loc('#uk-fill').click()
  assert loc('#uk-names').input_value().splitlines()[-1]=='Lodge '+str(n)
  loc('#uk-names').evaluate("""el=>{el.value=el.value.replace('Lodge 1\\n','Lodge 2\\n');el.dispatchEvent(new Event('input'))}""")
  loc('#uk-sites button:not([type])').click()
  assert 'repeats' in loc('#uk-feedback').inner_text()
  t.once('dialog',lambda d:d.accept());loc('#uk-fill').click()
  loc('#uk-sites button:not([type])').click()
  loc('#uk-list summary').wait_for()
  assert t.evaluate('testRows.length')==n
  assert t.evaluate('testRanges.length')==math.ceil(n/250)+1
  assert loc('#billing-review').is_hidden()
  loc('#uk-list summary').click()
  assert loc('#uk-list li').count()==50
  loc('#uk-list-pages input').fill('Lodge '+str(n))
  assert loc('#uk-list li').inner_text()=='Lodge '+str(n)
  fits()
  loc('#guest-open').click()
  loc('#g-shift-search').fill('Lodge '+str(n));loc('#g-results button').first.click()
  assert not loc('dialog [data-go=forwarded]').count()
  click('internal')
  loc('dialog h2').filter(has_text='Kept in house').wait_for()
  click('open')
  loc('#g-results button').first.click();click('resolved');click('yes')
  loc('dialog h2').filter(has_text='Marked resolved').wait_for()
  assert t.evaluate('saved[0].state')=='resolved'
  click('codes');click('create')
  loc('#gsite').fill('Test Park')
  click('auto')
  assert str(n) in loc('dialog button[type=submit]').inner_text()
  click('nextpage');assert '51–100' in loc('#gcount').inner_text()
  loc('#gfilter').fill('Lodge '+str(n))
  assert loc('.gprops input[type=checkbox]').is_checked()
  loc('dialog .gcheck input').check()
  loc('dialog button[type=submit]').click()
  loc('#g-poster-unit').wait_for()
  assert t.evaluate('testSites[0].units.length')==n
  loc('#g-poster-unit').select_option(label='Lodge '+str(n))
  link=loc('dialog input[readonly]').input_value()
  assert token+'~' in link and link.startswith(guesturl)
  assert loc('#g-batch option').count()==math.ceil(n/50)
  loc('#g-batch').select_option(str(((n-1)//50)*50));click('batch')
  loc('[data-go="batchprint"]').wait_for(timeout=17000)
  assert loc('.g-unit-sheet').count()==(n-1)%50+1
  assert loc('.g-unit-title').last.text_content()=='Lodge '+str(n)
  fits()
  t.goto(link);loc('#gplace').wait_for()
  assert loc('#gplace').input_value()=='Lodge '+str(n)
  loc('#gplace').fill(str(n))
  loc('#glocations button').first.click()
  loc('[data-kind=routine]').click();loc('#gissue').fill('Dripping tap')
  loc('form button[type=submit]').click()
  loc('.gref').wait_for()
  assert submits[0]['u']=='unit-'+str(n) and submits[0]['t']==token
  fits()
  print('PASS manager, import, search, report workflow, QR, last poster and guest form',width,n)
 except Exception:
  print('FAIL',width,n,problem,errors,unknown,t.locator('body').inner_text()[-550:],t.evaluate('window.testCalls?.slice(-10)'))
  raise
 finally:ctx.close()
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH',p.chromium.executable_path),args=['--no-sandbox'])
 for width,n in [(390,1001),(1280,2000),(320,1000),(390,1500),(390,101),(390,100)]:exercise(b,width,n)
 for issue in ['duplicate','short','changed','expired']:exercise(b,390,1500,issue)
 exercise(b,390,100,admin=True)
 b.close()
