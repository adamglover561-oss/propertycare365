// Commercial production only. Server-side sending credential required.
const project='https://banoyvyvkbnpbkwktoyo.supabase.co';
const site='https://propertycare360-commercial.onrender.com';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const reply=(v:unknown,status=200)=>Response.json(v,{status,headers:{'Cache-Control':'no-store'}});
Deno.serve(async req=>{
 if(req.method!=='POST')return reply({ok:false},405);
 const token=req.headers.get('x-pc360-worker-token')??'';
 const service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')??'';
 if(Deno.env.get('SUPABASE_URL')!==project||!service||!/^[0-9a-f-]{72}$/.test(token))return reply({ok:false},401);
 const key=Deno.env.get('PC360_COMMERCIAL_RESEND_KEY')??'';
 if(!key)return reply({state:'sender_unconfigured'},503);
 async function rpc(name:string,params:unknown){
  const r=await fetch(project+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'Content-Type':'application/json'},body:JSON.stringify(params),signal:AbortSignal.timeout(6500)});
  if(!r.ok)throw Error('queue');return r.json();
 }
 try{
  const [q]=await rpc('pc360_prod_notify_claim',{p_token:token});
  if(!q)return reply({processed:0});
  let state='provider_unknown',ref=null;
  if(q.site_url!==site||!uuid.test(q.id)||!uuid.test(q.event_id)||typeof q.recipient!=='string'||!['fault','invitation','registration'].includes(q.kind)){
   state='sender_unconfigured';
  }else{
   try{
    const invite=q.kind==='invitation', registration=q.kind==='registration';
    const message=registration?'A new business has registered for Property Care 360 Commercial. Sign in to review its onboarding progress. Registration is not a paid membership.\n\nReference: '+q.event_id+'\n'+site+'/':invite?'You have been invited by your business owner to report maintenance issues through Property Care 360 Commercial. Use your invited email address. This invitation expires after seven days.\n\n'+site+'/?customer=1#invite='+q.event_id+'\n\nIf you did not expect this invitation, ignore this email.': 'A new maintenance request is available in Property Care 360 Commercial. Sign in to review the property, reported issue and urgency.\n\nReference: '+q.event_id+'\n'+site+'/\n\nA recorded request does not confirm attendance.';
    const r=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','Idempotency-Key':'pc360-commercial-prod-'+q.id},body:JSON.stringify({from:'Property Care 360 <alerts@propertycare360.co.uk>',to:[q.recipient],subject:registration?'Property Care 360 — new business registration':invite?'Your Property Care 360 property invitation':'Property Care 360 — new maintenance request',text:message}),signal:AbortSignal.timeout(8000)});
    if(r.ok){const data=await r.json();if(typeof data.id==='string'&&uuid.test(data.id)){state='provider_accepted';ref=data.id;}}
    else if(r.status>=400&&r.status<500)state='provider_rejected';
   }catch{/* Unknown outcomes require reconciliation; avoid duplicate sends. */}
  }
  const done=await rpc('pc360_prod_notify_finish',{p_token:token,p_id:q.id,p_lease:q.lease,p_state:state,p_ref:ref});
  return reply({processed:done?1:0,state:done?state:'provider_unknown'});
 }catch{return reply({ok:false},503);}
});