const STAGING='https://enswcgozxupywqxpvits.supabase.co';
const ORIGIN='https://propertycare360-business-testing.onrender.com';
const headers={'Access-Control-Allow-Origin':ORIGIN,'Access-Control-Allow-Headers':'authorization, apikey, content-type, x-client-info','Access-Control-Allow-Methods':'POST, OPTIONS','Cache-Control':'no-store','Vary':'Origin'};
const reply=(v:unknown,status=200)=>Response.json(v,{headers,status});
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
Deno.serve(async req=>{
 if(req.headers.get('origin')!==ORIGIN)return reply({state:'not_allowed'},403);
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(req.method!=='POST')return reply({state:'not_allowed'},405);
 const token=req.headers.get('authorization')??'';
 const service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')??'';
 const anon=Deno.env.get('SUPABASE_ANON_KEY')??'';
 if(Deno.env.get('SUPABASE_URL')!==STAGING||!service||!anon||!token.startsWith('Bearer '))return reply({state:'not_allowed'},401);
 let id;try{id=(await req.json()).invite_id}catch{return reply({state:'invalid'},400)}
 if(typeof id!=='string'||!uuid.test(id))return reply({state:'invalid'},400);
 try{
  const auth=await fetch(STAGING+'/auth/v1/user',{headers:{apikey:anon,Authorization:token},signal:AbortSignal.timeout(6000)});
  if(!auth.ok)return reply({state:'not_allowed'},401);
  const user=await auth.json();
  if(!uuid.test(user.id??'')||!user.email_confirmed_at)return reply({state:'not_allowed'},401);
  // This is intentionally OFF unless independently configured for an approved test inbox.
  const key=Deno.env.get('PC360_ALERT_RESEND_KEY')??'';
  const allowed=Deno.env.get('PC360_INVITE_TEST_TO')??'';
  if(Deno.env.get('PC360_INVITE_MODE')!=='single_test'||!key||!allowed)return reply({state:'test_sender_disabled'});
  async function rpc(name:string,body:unknown){
   const res=await fetch(STAGING+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'Content-Type':'application/json'},body:JSON.stringify(body),signal:AbortSignal.timeout(6500)});
   if(!res.ok)throw Error('database');
   return await res.json();
  }
  const [claim]=await rpc('pc360_ss_claim_test_invite',{p_invite:id,p_owner:user.id,p_allowed_email:allowed});
  if(!claim||claim.email!==allowed.trim().toLowerCase())return reply({state:'not_queued_for_test'});
  let state='provider_unknown',ref=null;
  try{
   const send=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','Idempotency-Key':'pc360-staging-invite-'+id},body:JSON.stringify({from:'Property Care 360 <alerts@propertycare360.co.uk>',to:[claim.email],subject:'[STAGING TEST] Your Property Care 360 invitation',text:'This is a test invitation, not an active maintenance contract. Sign in with the invited email address and accept within seven days: '+ORIGIN+'/business-preview/staging/access/#invite='+id+'\n\nNo payment or attendance is arranged.'}),signal:AbortSignal.timeout(8000)});
   if(send.ok){const r=await send.json();if(typeof r.id==='string'&&uuid.test(r.id)){state='provider_accepted';ref=r.id;}}
   else if(send.status>=400&&send.status<500)state='provider_rejected';
  }catch{/* Unknown provider outcomes must not be retried automatically. */}
  const recorded=await rpc('pc360_ss_finish_test_invite',{p_invite:id,p_state:state,p_ref:ref});
  return reply({state:recorded?state:'provider_unknown'});
 }catch{return reply({state:'unavailable'},503)}
});