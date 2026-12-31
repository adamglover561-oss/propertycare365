const STAGING='https://enswcgozxupywqxpvits.supabase.co';
const SUBJECT='[STAGING TEST] Property Care 360 fault alert';
const BODY='A test plumbing fault was reported for Caravan TEST-01: no hot water. This is a staging test. No attendance is needed.';
const json=(v,status=200)=>Response.json(v,{status,headers:{'Cache-Control':'no-store'}});
function equals(a,b){if(a.length!==b.length)return false;let n=0;for(let i=0;i<a.length;i++)n|=a.charCodeAt(i)^b.charCodeAt(i);return n===0;}
Deno.serve(async request=>{
 if(request.method!=='POST')return json({ok:false},405);
 const url=Deno.env.get('SUPABASE_URL'),service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')??'';
 const hook=Deno.env.get('PC360_ALERT_RUNNER_TOKEN')??'';
 const supplied=request.headers.get('x-pc360-runner-token')??'';
 if(url!==STAGING||!service||hook.length<32||!equals(hook,supplied))return json({ok:false},401);
 async function rpc(name,params={}){
  const r=await fetch(url+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'Content-Type':'application/json'},body:JSON.stringify(params),signal:AbortSignal.timeout(8000)});
  if(!r.ok)throw new Error('staging_queue_rpc');
  return await r.json();
 }
 try{
  const [job]=await rpc('pc360_staging_claim_one_alert');
  if(!job)return json({ok:true,state:'idle'});
  let result='dry_run', providerRef=null;
  if(job.allow_send){
   const allowed=Deno.env.get('PC360_ALERT_TEST_TO')??'';
   const key=Deno.env.get('PC360_ALERT_RESEND_KEY')??'';
   const live=Deno.env.get('PC360_ALERT_MODE')==='single_test';
   if(!live||!key||!allowed||!equals(job.recipient??'',allowed)){result='sender_unconfigured';}
   else{
    try{
     const r=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','Idempotency-Key':'pc360-staging-fault-'+job.job_id},body:JSON.stringify({from:'Property Care 360 <alerts@propertycare360.co.uk>',to:[allowed],subject:SUBJECT,text:BODY}),signal:AbortSignal.timeout(8000)});
     if(r.ok){
      const data=await r.json();providerRef=typeof data.id==='string'&&/^[0-9a-fA-F-]{36}$/.test(data.id)?data.id:null;
      result=providerRef?'provider_accepted':'temporary_error';
     } else {result=(r.status===408||r.status===429||r.status>=500)?'temporary_error':'permanent_error';}
    }catch{result='temporary_error';}
   }
  }
  const updated=await rpc('pc360_staging_finish_alert',{p_job:job.job_id,p_lease:job.lease_token,p_result:result,p_provider_ref:providerRef});
  return json({ok:!!updated,state:updated?result:'lease_lost'},updated?200:409);
 }catch{return json({ok:false,state:'runner_error'},503);}
});
