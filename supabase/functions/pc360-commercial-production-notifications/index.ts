// Commercial production only. Server-side sending credential required.
const project='https://banoyvyvkbnpbkwktoyo.supabase.co';
const site='https://propertycare360-commercial.onrender.com';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const reply=(v:unknown,status=200)=>Response.json(v,{status,headers:{'Cache-Control':'no-store'}});
// Only include labels from the leased invitation. Do not include job or tenant details.
function displayName(raw:unknown){
 return String(raw??'').replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2066-\u2069]/g,' ')
  .replace(/(?:https?:\/\/|www\.)\S+|\b[\w-]+(?:\.[\w-]+)+\b/gi,'[link removed]')
  .replace(/\s+/g,' ').trim().slice(0,150);
}
function teamEmail(info:{company:string,sites:string[]},event:string){
 if(!info||!Array.isArray(info.sites)||!info.sites.length||info.sites.length>100)throw Error('No pending sites');
 const company=displayName(info.company)||'Your business';
 const names=info.sites.map(v=>displayName(v)||'Unnamed property');
 const scope=names.length===1?names[0]:names.length+' properties';
 const subject='Property Care 360 invitation · '+company.slice(0,78)+' · '+scope.slice(0,84);
 const text=[
  'You have been invited to report maintenance issues for '+company+'.',
  (names.length===1?'Property':'Properties ('+names.length+')')+'\n'+names.map(n=>'• '+n).join('\n'),
  'Open your invitation\n'+site+'/?customer=1#invite='+event,
  'Use the email address that received this invitation. If you are new, create an account and confirm your email. Sign in, review the properties and choose Accept invitation. You do not need to create a business or enter payment details.',
  'You can report faults and track your own requests at the selected properties.',
  'This invitation expires seven days after it was created. If you did not expect it, ignore this email.'
 ].join('\n\n');
 return {subject,text};
}
function quotaNumber(raw:string|null){
 if(raw===null||!/^\d{1,9}$/.test(raw.trim()))return null;
 return Number(raw);
}
function retrySeconds(value:string|null){
 const numeric=quotaNumber(value);
 if(numeric!==null||!value)return numeric;
 const at=Date.parse(value);
 return Number.isFinite(at)?Math.max(0,Math.min(86400,Math.ceil((at-Date.now())/1000))):null;
}
const notices:Record<string,[string,string]>={
 guest:['New guest report for your site','A guest has reported a maintenance issue. Open Guest reports in your Commercial dashboard and check the location. Ask your team to handle the issue. No engineer has been booked.'],
 guest_urgent:['Guest report needs prompt attention','A guest has flagged a water leak, a loss of heating or hot water, or a safety concern. Check Guest reports now and contact the site team directly. No engineer has been booked.'],
 guest_check:['TEST — Commercial guest report alert','This is a delivery test for Adam. No guest is waiting, no job has been created and no call-out is required.'],
 escalation:['Urgent fault still awaiting review','This urgent issue has been waiting for at least 15 minutes. Review it now and contact the site directly.'],
 booking:['Appointment booked or updated','Your maintenance appointment is confirmed. Check the date, UK time and property in your Commercial account.'],
 change:['Appointment removed','A previously booked appointment is no longer scheduled. Check your requests or contact maintenance to arrange a new date.'],
 completion:['Visit completed','Your engineer has recorded the visit. Review their findings and any follow-up actions under Jobs. Filed PDF reports are available under Records.'],
 reminder:['Service or inspection due','A recorded service or inspection date is approaching or due today. Check your dashboard and arrange the visit if needed. This reminder does not book an appointment.'],
 monthly:['Monthly maintenance report available','Your maintenance report for the previous month is available under Records. Sign in to review or print it.']
};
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
  const started=Date.now();
  let processed=0,lastState='';
  // Claim just one message at a time and re-evaluate alert priority before each send.
  for(let index=0;index<5;index++){
   if(index>0){
    if(Date.now()-started>6500)break;
    await new Promise(resolve=>setTimeout(resolve,200));
   }
   const [q]=await rpc('pc360_prod_notify_claim',{p_token:token});
   if(!q)break;
   let day:number|null=null,month:number|null=null,retry:string|null=null,seconds:number|null=null;
   let state='provider_unknown',ref=null;
   if(q.site_url!==site||!uuid.test(q.id)||!uuid.test(q.event_id)||typeof q.recipient!=='string'||(!['fault','invitation','registration'].includes(q.kind)&&!Object.hasOwn(notices,q.kind))){
    state='sender_unconfigured';
   }else{
    try{
     const invite=q.kind==='invitation', registration=q.kind==='registration';
     const team=invite?teamEmail(await rpc('pc360_prod_invite_labels',{p_id:q.id,p_lease:q.lease}),q.event_id):null;
     const notice=Object.hasOwn(notices,q.kind)?notices[q.kind]:null;
     const message=notice?notice[1]+(['escalation','booking','change','completion'].includes(q.kind)?'\n\nJob reference '+q.event_id:'')+'\n\n'+site+(q.kind==='escalation'?'/':q.kind.startsWith('guest')?'/?customer=1&guestReports=1':'/?customer=1'):registration?'A new business has registered for Property Care 360 Commercial. Sign in to review its onboarding progress. Registration is not a paid membership.\n\nReference: '+q.event_id+'\n'+site+'/':team?team.text: 'A new maintenance request is available in Property Care 360 Commercial. Sign in to review the property, reported issue and urgency.\n\nReference: '+q.event_id+'\n'+site+'/\n\nA recorded request does not confirm attendance.';
     const r=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','Idempotency-Key':'pc360-commercial-prod-'+q.id},body:JSON.stringify({from:'Property Care 360 <alerts@propertycare360.co.uk>',to:[q.recipient],subject:notice?'Property Care 360 — '+notice[0]:registration?'Property Care 360 — new business registration':team?team.subject:'Property Care 360 — new maintenance request',text:message}),signal:AbortSignal.timeout(8000)});
     day=quotaNumber(r.headers.get('x-resend-daily-quota'));
     month=quotaNumber(r.headers.get('x-resend-monthly-quota'));
     if(r.ok){const data=await r.json();if(typeof data.id==='string'&&uuid.test(data.id)){state='provider_accepted';ref=data.id;}}
     else if((invite||notice||registration||q.kind==='fault')&&r.status===429){
      const error=await r.json().catch(()=>null);
      retry=error?.name==='daily_quota_exceeded'?'daily':error?.name==='monthly_quota_exceeded'?'monthly':'rate';
      seconds=retrySeconds(r.headers.get('retry-after'));
      state='deferred';
     }
     else if(r.status>=400&&r.status<500)state='provider_rejected';
    }catch{/* Unknown outcomes require reconciliation; avoid duplicate sends. */}
   }
   const done=await rpc('pc360_prod_notify_settle',{p_token:token,p_id:q.id,p_lease:q.lease,p_state:state,p_ref:ref,p_used_day:day,p_used_month:month,p_retry_reason:retry,p_retry_seconds:seconds});
   if(!done)return reply({processed,state:'provider_unknown'});
   processed++;
   lastState=state;
   if(q.kind!=='invitation'||state!=='provider_accepted')break;
  }
  return reply(processed?{processed,state:lastState}:{processed:0});
 }catch{return reply({ok:false},503);}
});
