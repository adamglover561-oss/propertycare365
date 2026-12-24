// Only signed-in users may submit a PDF. The storage bucket and file keys are never arbitrary.
const maximum=10*1024*1024;
const uuid='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const certPath=new RegExp('^('+uuid+')/('+uuid+')[.]pdf$');
const jobPath=new RegExp('^job-reports/('+uuid+')/([0-9a-f]{64})[.]pdf$');
const userId=new RegExp('^'+uuid+'$');
const bucket='pc360-business-certificates';
const origins=new Set(['https://propertycare360-commercial.onrender.com']);
const cors={
 'Access-Control-Allow-Methods':'POST, OPTIONS',
 'Access-Control-Allow-Headers':'authorization, apikey, content-type, x-client-info, x-pc360-path, x-pc360-title, x-pc360-inspection',
 'Access-Control-Allow-Origin':'https://propertycare360-commercial.onrender.com',
 'Cache-Control':'no-store','Vary':'Origin',
};
const result=(status:number,code:string)=>Response.json({code},{status,headers:cors});

async function readPdf(body:ReadableStream<Uint8Array>|null) {
 const reader=body?.getReader();
 if(!reader)return null;
 // One fixed limit also applies to chunked transfers and unreliable Content-Length.
 const data=new Uint8Array(maximum);
 let used=0;
 try{
  for(;;){
   const {done,value}=await reader.read();
   if(done)break;
   if(used+value.length>maximum){await reader.cancel();return null}
   data.set(value,used);used+=value.length;
  }
  return data.subarray(0,used);
 }finally{reader.releaseLock()}
}
export async function handlePdf(req:Request,env:(name:string)=>string|undefined,send:typeof fetch,valid:(bytes:Uint8Array)=>Promise<boolean>){
 try{
  const origin=req.headers.get('origin');
  if(origin&&!origins.has(origin))return result(403,'origin');
  if(req.method==='OPTIONS'){
   // Fail preflight closed if server credentials are not configured. Never return them.
   const cfg=JSON.parse(env('SUPABASE_PUBLISHABLE_KEYS')||'{}').default||env('PC360_BILLING_PUBLISHABLE_KEY')||env('SUPABASE_ANON_KEY');
   const writeKey=JSON.parse(env('SUPABASE_SECRET_KEYS')||'{}').default||env('SUPABASE_SERVICE_ROLE_KEY');
   if(!cfg||!writeKey||!/^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(env('SUPABASE_URL')||''))return result(503,'config');
   return new Response(null,{status:204,headers:cors});
  }
  if(req.method!=='POST')return result(405,'method');
  const authorization=req.headers.get('authorization')||'';
  if(!/^Bearer [A-Za-z0-9._-]+$/i.test(authorization))return result(401,'sign_in');
  const path=req.headers.get('x-pc360-path')||'';
  const job=jobPath.exec(path),cert=certPath.exec(path);
  if(!job&&!cert)return result(400,'path');
  let title='';
  const inspection=req.headers.get('x-pc360-inspection')||'';
  if(inspection&&(!cert||!userId.test(inspection)))return result(400,'inspection');
  if(job||inspection){
   try{title=decodeURIComponent(req.headers.get('x-pc360-title')||'').trim()}catch{return result(400,'title')}
   if(!title||title.length>(job?120:150)||/[\u0000-\u001f\u007f]/.test(title))return result(400,'title');
  }
  // The portal's Supabase SDK sends a Blob as application/octet-stream.
  // Both transports go through the same mandatory binary PDF validation.
  if(!['application/pdf','application/octet-stream'].includes(req.headers.get('content-type')?.split(';')[0].toLowerCase()||'')||req.headers.has('content-encoding'))return result(415,'pdf_only');
  if(Number(req.headers.get('content-length'))>maximum)return result(413,'max_10mb');
  const url=env('SUPABASE_URL')!;
  const key=JSON.parse(env('SUPABASE_PUBLISHABLE_KEYS')||'{}').default||env('PC360_BILLING_PUBLISHABLE_KEY')||env('SUPABASE_ANON_KEY');
  if(!key||!/^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(url))return result(503,'config');
  const read=(path:string)=>send(url+path,{headers:{apikey:key,authorization},redirect:'error',signal:AbortSignal.timeout(8000)});
  const u=await read('/auth/v1/user');
  if(!u.ok)return result(u.status>=500?503:401,'sign_in');
  const user=await u.json();
  if(!userId.test(user.id)||!user.email_confirmed_at||user.is_anonymous)return result(403,'verified_account');
  const visible=async (query:string)=>{
   const response=await read('/rest/v1/'+query+'&limit=1');
   if(!response.ok)throw Error('record lookup');
   const rows=await response.json();
   return Array.isArray(rows)&&rows.length===1;
  };
  // Use the caller's RLS context for every record and role check. Never accept an ID from user metadata.
  async function authorised(){
   if(cert){
    if(!await visible('pc360_business_members?select=org_id&org_id=eq.'+cert[1]+'&user_id=eq.'+user.id+'&role=eq.manager'))return false;
    if(inspection)return await visible('pc360_business_inspections?select=id&id=eq.'+inspection+'&org_id=eq.'+cert[1]);
    return await visible('pc360_business_certificates?select=id&id=eq.'+cert[2]+'&org_id=eq.'+cert[1]);
   }
   return !!job&&await visible('pc360_business_job_assignments?select=job_id&job_id=eq.'+job[1]+'&engineer_user_id=eq.'+user.id)
    &&await visible('pc360_business_jobs?select=id&id=eq.'+job[1]+'&status=eq.Completed&completed_at=not.is.null');
  }
  if(!await authorised())return result(403,'not_authorised');
  const bytes=await readPdf(req.body);
  if(!bytes)return result(413,'max_10mb');
  if(!await valid(bytes))return result(422,'incomplete_pdf');
  const sha256=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),x=>x.toString(16).padStart(2,'0')).join('');
  if(job&&job[2]!==sha256)return result(422,'wrong_report');
  if(cert&&inspection){
   const idBytes=new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(['pc360-certificate-v1',cert[1],inspection,sha256].join('/')))).slice(0,16);
   idBytes[6]=(idBytes[6]&15)|128;idBytes[8]=(idBytes[8]&63)|128;
   const idHex=Array.from(idBytes,x=>x.toString(16).padStart(2,'0')).join('');
   const expected=[idHex.slice(0,8),idHex.slice(8,12),idHex.slice(12,16),idHex.slice(16,20),idHex.slice(20)].join('-');
   if(cert[2]!==expected)return result(422,'wrong_certificate_reference');
  }
  // Recheck the permission after the body and parser have finished, including slow phone uploads.
  if(!await authorised())return result(403,'not_authorised');
  // A new certificate record is created only after binary validation. The client supplies
  // a deterministic UUID scoped to the inspection and content, so retries reuse the record.
  if(cert&&inspection){
   const exact='pc360_business_certificates?select=id&id=eq.'+cert[2]+'&org_id=eq.'+cert[1]+'&inspection_id=eq.'+inspection;
   if(!await visible(exact)){
    const insert=await send(url+'/rest/v1/pc360_business_certificates',{method:'POST',
      headers:{apikey:key,authorization,'content-type':'application/json','Prefer':'return=minimal'},
      body:JSON.stringify({id:cert[2],org_id:cert[1],inspection_id:inspection,title}),
      redirect:'error',signal:AbortSignal.timeout(8000)});
    // The original request may have inserted the same row before its response was lost.
    if(!insert.ok&&insert.status!==409)return result(502,'record_not_confirmed');
    if(!await visible(exact))return result(409,'record_mismatch');
   }
   if(!await authorised())return result(403,'not_authorised');
  }
  // Only the immutable, validated insert uses the server credential. No client headers are forwarded.
  const secret=JSON.parse(env('SUPABASE_SECRET_KEYS')||'{}').default||env('SUPABASE_SERVICE_ROLE_KEY');
  if(!secret)return result(503,'config');
  const form=new FormData();
  form.set('cacheControl','0');
  form.set('metadata',JSON.stringify({...(job?{title}:{}),sha256,validated:'pc360-pdf-1'}));
  form.set('file',new Blob([bytes],{type:'application/pdf'}),'document.pdf');
  const headers:Record<string,string>={apikey:secret,'x-upsert':'false'};
  if(!secret.startsWith('sb_secret_'))headers.authorization='Bearer '+secret;
  const write=await send(url+'/storage/v1/object/'+bucket+'/'+path,{method:'POST',headers,body:form,redirect:'error',signal:AbortSignal.timeout(30000)});
  if(!write.ok){
   const info=await write.json().catch(()=>({}));
   if(write.status===409||String(info.statusCode)==='409'||['Duplicate','ResourceAlreadyExists','KeyAlreadyExists'].includes(info.error)){
    // A duplicate is successful only when the caller can read the existing immutable
    // object and its digest is byte-for-byte identical. Never overwrite or delete it.
    const existing=await read('/storage/v1/object/authenticated/'+bucket+'/'+path);
    if(!existing.ok)return result(409,'already_filed_unconfirmed');
    const prior=await readPdf(existing.body);
    if(!prior)return result(409,'already_filed_different_pdf');
    const storedHash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',prior)),x=>x.toString(16).padStart(2,'0')).join('');
    return storedHash===sha256?result(200,'already_stored'):result(409,'already_filed_different_pdf');
   }
   return result(502,'not_stored');
  }
  return result(201,'stored');
 }catch{return result(503,'try_again')}
}
