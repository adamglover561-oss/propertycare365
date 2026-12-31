const STAGING='https://enswcgozxupywqxpvits.supabase.co';
const SUBJECT='[STAGING TEST] Property Care 360 fault alert';
const MESSAGE='A test plumbing fault was reported for Caravan TEST-01: no hot water. This is a staging test. No attendance is needed.';
const noCache={headers:{'Cache-Control':'no-store'}};
const reply=(value,status=200)=>Response.json(value,{...noCache,status});
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
Deno.serve(async req=>{
 if(req.method!=='POST')return reply({ok:false},405);
 const url=Deno.env.get('SUPABASE_URL'),service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')??'';
 const token=req.headers.get('x-pc360-campaign-token')??'';
 if(url!==STAGING||!service||!/^[a-f0-9]{64}$/.test(token))return reply({ok:false},401);
 let campaign;try{campaign=(await req.json()).campaign;}catch{return reply({ok:false},400);}
 if(typeof campaign!=='string'||!uuid.test(campaign))return reply({ok:false},400);
 async function rpc(name,params){
  const r=await fetch(STAGING+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'Content-Type':'application/json'},body:JSON.stringify(params),signal:AbortSignal.timeout(6500)});
  if(!r.ok)throw new Error('queue_rpc');
  return await r.json();
 }
 try{
  const [job]=await rpc('pc360_claim_commercial_fault_test',{p_campaign:campaign,p_token:token});
  if(!job)return reply({ok:false},404);
  let result='simulated_failure',ref=null;
  if(job.mode==='send_once'){
   const key=Deno.env.get('PC360_ALERT_RESEND_KEY')??'',allowed=Deno.env.get('PC360_ALERT_TEST_TO')??'';
   const enabled=Deno.env.get('PC360_ALERT_MODE')==='single_test';
   if(!enabled||!key||!allowed||job.recipient!==allowed){result='sender_unconfigured';}
   else{
    result='provider_unknown';
    try{
     const r=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','Idempotency-Key':'pc360-staging-browser-fault-'+job.job_id},body:JSON.stringify({from:'Property Care 360 <alerts@propertycare360.co.uk>',to:[allowed],subject:SUBJECT,text:MESSAGE+'\n\nTest request reference: '+job.job_id}),signal:AbortSignal.timeout(8000)});
     if(r.ok){
      const data=await r.json();
      if(typeof data.id==='string'&&uuid.test(data.id)){ref=data.id;result='provider_accepted';}
     }else if(r.status>=400&&r.status<500){result='provider_rejected';}
    }catch{/* Do not retry a one-email test after an unknown provider result. */}
   }
  }
  const ok=await rpc('pc360_finish_commercial_fault_test',{p_job:job.job_id,p_lease:job.lease_token,p_result:result,p_provider_ref:ref});
  return reply({ok:!!ok},ok?200:409);
 }catch{return reply({ok:false},503);}
});
