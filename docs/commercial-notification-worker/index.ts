// Staging only. Production deployment must use its own project and sending credentials.
const project='https://enswcgozxupywqxpvits.supabase.co';
const origin='https://propertycare360-business-testing.onrender.com';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const response=(v:unknown,status=200)=>Response.json(v,{status,headers:{'Cache-Control':'no-store'}});
Deno.serve(async req=>{
 if(req.method!=='POST')return response({ok:false},405);
 const token=req.headers.get('x-pc360-worker-token')??'';
 const service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')??'';
 if(Deno.env.get('SUPABASE_URL')!==project||!service||!/^[0-9a-f-]{72}$/.test(token))return response({ok:false},401);
 async function rpc(name:string,params:unknown){
  const r=await fetch(project+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'Content-Type':'application/json'},body:JSON.stringify(params),signal:AbortSignal.timeout(6500)});
  if(!r.ok)throw Error('queue');return r.json();
 }
 try{
 const [q]=await rpc('pc360_notify_claim',{p_token:token});
 if(!q)return response({processed:0});
 let state='sender_unconfigured',ref=null;
 const key=Deno.env.get('PC360_ALERT_RESEND_KEY')??'';
 if(key&&q.test_only===true&&q.site_url===origin&&uuid.test(q.event_id)&&typeof q.recipient==='string'&&['fault','invitation'].includes(q.kind)){
  const invite=q.kind==='invitation';
  state='provider_unknown';
  try{
   const r=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','Idempotency-Key':'pc360-commercial-notify-'+q.id},body:JSON.stringify({
    from:'Property Care 360 <alerts@propertycare360.co.uk>',to:[q.recipient],
    subject:invite?'[STAGING TEST] Property Care 360 staff invitation':'[STAGING TEST] Property Care 360 new fault',
    text:invite?'Fictional invitation test. Sign in with the invited email and accept within seven days: '+origin+'/business-preview/staging/access/#invite='+q.event_id+' . No real maintenance contract is created.':'A fictional fault was submitted. Reference: '+q.event_id+' . View your test job queue: '+origin+'/business-preview/staging/?admin=1 . No attendance is required.'
   }),signal:AbortSignal.timeout(8000)});
   if(r.ok){const data=await r.json();if(typeof data.id==='string'&&uuid.test(data.id)){state='provider_accepted';ref=data.id;}}
   else if(r.status>=400&&r.status<500){state='provider_rejected';}
  }catch{/* An uncertain send is flagged for manual reconciliation, not blindly retried. */}
 }
 const done=await rpc('pc360_notify_finish',{p_token:token,p_id:q.id,p_lease:q.lease,p_state:state,p_ref:ref});
 return response({processed:done?1:0,state:done?state:'provider_unknown'});
 }catch{return response({ok:false},503)}
});