"""Offline browser journeys. Intercept every request. Run with Python Playwright and installed WebKit and Chromium."""
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
import traceback
html=(Path(__file__).resolve().parents[1]/'public/commercial-production-admin/index.html').read_text()
mock="""export function createClient(){
let role='',user=null;
const org='10000000-0000-4000-8000-000000000001';
const original={id:'30000000-0000-4000-9000-000000000001',org_id:org,property_id:'prop',issue:'Return needed',status:'Completed',completion_outcome:'follow_up_required',completion_follow_up:'Check water supply',completed_at:'2026-12-10',created_at:'2026-12-09'};
const repair={...original,id:'30000000-0000-4000-9000-000000000002',issue:'Return visit',completion_outcome:'resolved',completion_summary:'Fictional work complete',completion_follow_up:null,completed_at:'2026-12-12'};
const history=[original,repair,{...repair,id:'foreign',property_id:'other'},{...repair,id:'early',completed_at:'2026-12-08'},{...repair,id:'cancelled',status:'Cancelled'}];
let link=null;
function result(data){return {data:structuredClone(data),error:null,select(){return this},eq(k,v){this.data=this.data.filter(x=>x[k]===v);return this},in(k,l){this.data=this.data.filter(x=>l.includes(x[k]));return this},gt(k,v){this.data=this.data.filter(x=>x[k]>v);return this},order(){return this},range(i,j){this.data=this.data.slice(i,j+1);return this},limit(){return this},maybeSingle(){return {data:this.data[0]||null}}}}
return {auth:{
 signInWithPassword:async({email})=>{role=email.split('@')[0];user={id:'qa',email,email_confirmed_at:'yes'};return {error:null}},
 getUser:async()=>({data:{user}}),onAuthStateChange:()=>{},getSession:async()=>({data:{session:user?{user}:null}}),signOut:async()=>{user=null;role='';return {error:null}}},
 functions:{invoke:async()=>({data:{enabled:false,eligible:false,reasons:['checkout_not_enabled'],subscription_status:'none',membership_active:false}})},
 storage:{from:()=>({list:async()=>({data:[]})})},
 from:(name)=>result(({
 pc360_business_members:['manager','viewer'].includes(role)?[{role,org_id:org,user_id:'qa'}]:[],
 pc360_business_jobs:history,
 pc360_business_job_assignments:[{engineer_user_id:'qa',job_id:original.id}],
 pc360_business_orgs:[{id:org,name:'Synthetic test portfolio'}],
 pc360_business_operators:['dual','office','offline'].includes(role)?[{user_id:'qa'}]:[],
 pc360_business_engineers:['engineer','dual'].includes(role)?[{user_id:'qa',display_name:'Test engineer'}]:[],
 pc360_business_properties:[{id:'prop',name:'QA Cottage',property_type:'rental',postcode:'PL25'}]
 })[name]||[]),
 rpc:(n,v)=>{
 if(n==='pc360_follow_up_links'&&role==='offline')return {data:null,error:{code:'PGRST202'}};
 if(n==='pc360_follow_up_links')return result(link?[link]:[]);
 if(n==='pc360_record_follow_up'){
  if(role!=='dual'||v.p_original!==original.id||v.p_repair!==repair.id||v.p_reverse!==(link?.link_id||null))throw Error('Wrong review parameters');
  link=link?null:{original:original.id,repair:repair.id,link_id:'receipt',linked_at:'2026-12-13'};
  return result('receipt');
 }
 return result(({pc360_prod_enrolment_status:true,pc360_prod_can_create_owner:true,pc360_guest_manager:0,pc360_prod_notification_enabled:true,pc360_commercial_operations:{jobs:[],accounts:[],reports:[],appointments:[],reminders:[],waiting:[]},pc360_ss_my_locations:role==='staff'?[{id:'prop',name:'QA Cottage'}]:[]})[n]??[])}
}}
"""
def route(r):
 u=r.request.url
 if u.startswith('https://esm.sh/'):r.fulfill(body=mock,content_type='text/javascript',headers={'Access-Control-Allow-Origin':'*'})
 elif u.startswith('https://propertycare360-commercial.onrender.com/'):r.fulfill(body=html,content_type='text/html')
 else:r.abort()
with sync_playwright() as pw:
 for agent in ['webkit','chromium']:
  bb=getattr(pw,agent).launch(executable_path=pw.webkit.executable_path if agent=='webkit' else os.environ.get('CHROMIUM_PATH',pw.chromium.executable_path))
  for role,mode,target,logout in [('new','c','#new-owner','#logout'),('manager','c','#guest-open','#logout'),('viewer','c','#owner-portfolio','#logout'),('staff','c','#staff-report','#logout'),('engineer','c','#engineer','#logout-engineer'),('dual','a','#operator','#admin-logout'),('office','a','#operator','#admin-logout'),('offline','a','#operator','#admin-logout'),('dual','c','separate administrator sign-in',None),('manager','a','does not have administrator access',None)]:
   ctx=bb.new_context(viewport={'width':390,'height':844},has_touch=True,is_mobile=True,service_workers='block')
   ctx.route('**/*',route);page=ctx.new_page();errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
   page.set_default_timeout(2600)
   try:
    page.goto('https://propertycare360-commercial.onrender.com/'+('?customer=1' if mode=='c' else ''))
    page.locator('#login-form [name=email]').fill(role+'@example.invalid')
    page.locator('#login-form [name=password]').fill('synthetic_browser_only')
    page.locator('#login-form button').click()
    if logout:
     page.locator(target).wait_for(state='visible')
     if role!='manager':assert not page.locator('#guest-open').is_visible()
     page.locator('#message').filter(has_text='Administrator signed in').wait_for() if mode=='a' else None
     assert page.locator('#admin-diary').is_visible()==(role=='dual')
     if role=='offline':
      page.locator('#owner-jobs [data-review=unknown]').wait_for()
      assert 'follow-up review needed' in page.locator('#owner-jobs').inner_text()
      assert not page.locator('#owner-jobs .repair-record button').count()
     if role=='dual':
      panel=page.locator('#owner-jobs .repair-record')
      panel.locator('summary').click()
      panel.get_by_text('Find completed repairs').click()
      assert panel.locator('select option').count()==2
      panel.locator('select').select_option(index=1)
      assert 'Fictional work complete' in panel.inner_text()
      assert not panel.locator('form').evaluate('f=>f.checkValidity()')
      assert page.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
      panel.locator('input').check()
      panel.get_by_text('Link repair and clear follow-up').click()
      page.locator('#owner-jobs [data-review=linked]').wait_for()
      page.locator('#admin-diary').click()
      page.locator('#engineer-jobs').get_by_text('Follow-up cleared',exact=False).wait_for()
      assert not page.locator('#operator').is_visible()
      assert not page.locator('#engineer .repair-record').count()
      assert 'Return to office' in page.locator('#back-engineer').inner_text()
      page.locator('#back-engineer').click()
      page.locator('#operator').wait_for()
      panel.locator('summary').click()
      panel.locator('input').check()
      panel.get_by_text('Reverse link and reopen review').click()
      page.locator('#owner-jobs [data-review=pending]').wait_for()
      page.locator('#admin-diary').click()
      page.locator('#engineer-jobs').get_by_text('follow-up review needed',exact=False).first.wait_for()
      assert 'Fictional work complete' not in page.locator('#engineer-jobs').inner_text()
      page.locator('#back-engineer').click()
      page.locator('#operator').wait_for()
     if role=='engineer':assert not page.locator('#back-engineer').is_visible()
     assert not errors,errors
     if role in ['manager','viewer']:
      for view in ['Properties','Jobs','Records','Account']:
       page.get_by_role('button',name=view,exact=True).first.click()
       page.locator('#customer-view-'+view.lower()).wait_for()
       assert page.evaluate('document.documentElement.scrollWidth<=innerWidth+1'),view
      assert page.locator('#staff-management').is_visible()==(role=='manager')
      logout='#dashboard-logout'
     page.locator(logout).click()
     page.locator('#login-form').wait_for(state='visible')
     assert not page.locator(target).is_visible()
    else:page.locator('#message').filter(has_text=target).wait_for()
    assert page.locator('#login-form [name=password]').input_value()==''
    print('PASS',agent,role,mode,flush=True)
   except Exception as ex:
    print('FAIL',agent,role,mode,str(ex)[:250],errors,page.locator('body').inner_text()[:450],flush=True)
    raise
   ctx.close()
  bb.close()
