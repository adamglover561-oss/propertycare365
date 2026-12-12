const project='https://enswcgozxupywqxpvits.supabase.co';
const reply=(v:unknown,status=200)=>Response.json(v,{status,headers:{'Cache-Control':'no-store'}});
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
Deno.serve(async req=>{
 if(req.method!=='POST')return reply({ok:false},405);
 const service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')??'',token=req.headers.get('x-pc360-probe-token')??'';
 if(Deno.env.get('SUPABASE_URL')!==project||!service||!/^[0-9a-f-]{72}$/.test(token))return reply({ok:false},401);
 let id;try{id=(await req.json()).id}catch{return reply({ok:false},400)}
 if(typeof id!=='string'||!uuid.test(id))return reply({ok:false},400);
 async function rpc(name:string,params:unknown){const r=await fetch(project+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'Content-Type':'application/json'},body:JSON.stringify(params),signal:AbortSignal.timeout(6000)});if(!r.ok)throw Error('database');return r.json()}
 try{
 const [probe]=await rpc('pc360_claim_commercial_email_probe',{p_id:id,p_token:token});
 if(!probe||!['invitation','fault'].includes(probe.kind))return reply({ok:false},404);
 const key=Deno.env.get('PC360_ALERT_RESEND_KEY')??'';
 let state='sender_unconfigured',ref=null;
 if(key){
 state='provider_unknown';
 try{
 const invitation=probe.kind==='invitation';
 const r=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','Idempotency-Key':'pc360-commercial-probe-'+id},body:JSON.stringify({from:'Property Care 360 <alerts@propertycare360.co.uk>',to:[probe.recipient],subject:invitation?'[TEST] Property Care 360 staff invitation':'[TEST] Property Care 360 fault notification',text:invitation?'Commercial invitation delivery test for the administrator. No property access has been granted and no action is required.':'Commercial fault notification delivery test for the administrator. Fictional fault only; no attendance is required.'}),signal:AbortSignal.timeout(8000)});
 if(r.ok){const data=await r.json();if(typeof data.id==='string'&&uuid.test(data.id)){state='provider_accepted';ref=data.id}}
 else if(r.status>=400&&r.status<500)state='provider_rejected';
 }catch{}
 }
 const recorded=await rpc('pc360_finish_commercial_email_probe',{p_id:id,p_state:state,p_ref:ref});
 return reply({state:recorded?state:'provider_unknown'});
 }catch{return reply({ok:false},503)}
});