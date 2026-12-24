import assert from 'node:assert/strict';
import {validatePdf} from '../supabase/functions/pc360-commercial-pdf/validatePdf.ts';
import {handlePdf} from '../supabase/functions/pc360-commercial-pdf/upload.ts';
const pass=[];
const A='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',B='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',org='11111111-1111-4111-8111-111111111111',job='22222222-2222-4222-8222-222222222222',cert='33333333-3333-4333-8333-333333333333';
const env=n=>({SUPABASE_URL:'https://fixture.supabase.co',SUPABASE_ANON_KEY:'mock-publishable',SUPABASE_SERVICE_ROLE_KEY:'mock-service-role'}[n]);
const hash=async b=>Buffer.from(await crypto.subtle.digest('SHA-256',b)).toString('hex');
// Reproducible generated one-page fictional fixtures, classic and compressed xref.
const normal=new Uint8Array(Buffer.from('JVBERi0xLjcKJYGBgYEKCjEgMCBvYmoKPDwKL1R5cGUgL1BhZ2VzCi9LaWRzIFsgNCAwIFIgXQovQ291bnQgMQo+PgplbmRvYmoKCjIgMCBvYmoKPDwKL1R5cGUgL0NhdGFsb2cKL1BhZ2VzIDEgMCBSCj4+CmVuZG9iagoKMyAwIG9iago8PAovUHJvZHVjZXIgPEZFRkYwMDcwMDA2NDAwNjYwMDJEMDA2QzAwNjkwMDYyMDAyMDAwMjgwMDY4MDA3NDAwNzQwMDcwMDA3MzAwM0EwMDJGMDAyRjAwNjcwMDY5MDA3NDAwNjgwMDc1MDA2MjAwMkUwMDYzMDA2RjAwNkQwMDJGMDA0ODAwNkYwMDcwMDA2NDAwNjkwMDZFMDA2NzAwMkYwMDcwMDA2NDAwNjYwMDJEMDA2QzAwNjkwMDYyMDAyOT4KL01vZERhdGUgKEQ6MjAyNjEyMjQxOTI2NTJaKQovQ3JlYXRvciA8RkVGRjAwNzAwMDY0MDA2NjAwMkQwMDZDMDA2OTAwNjIwMDIwMDAyODAwNjgwMDc0MDA3NDAwNzAwMDczMDAzQTAwMkYwMDJGMDA2NzAwNjkwMDc0MDA2ODAwNzUwMDYyMDAyRTAwNjMwMDZGMDA2RDAwMkYwMDQ4MDA2RjAwNzAwMDY0MDA2OTAwNkUwMDY3MDAyRjAwNzAwMDY0MDA2NjAwMkQwMDZDMDA2OTAwNjIwMDI5PgovQ3JlYXRpb25EYXRlIChEOjIwMjYxMjI0MTkyNjUyWikKPj4KZW5kb2JqCgo0IDAgb2JqCjw8Ci9UeXBlIC9QYWdlCi9QYXJlbnQgMSAwIFIKL1Jlc291cmNlcyA8PAovRm9udCA8PAovSGVsdmV0aWNhLTcwOTg0ODA3ODkgNSAwIFIKPj4KL1hPYmplY3QgPDwKPj4KL0V4dEdTdGF0ZSA8PAo+Pgo+PgovTWVkaWFCb3ggWyAwIDAgNTk1LjI4IDg0MS44OSBdCi9Bbm5vdHMgWyBdCi9Db250ZW50cyBbIDYgMCBSIF0KPj4KZW5kb2JqCgo1IDAgb2JqCjw8Ci9UeXBlIC9Gb250Ci9TdWJ0eXBlIC9UeXBlMQovQmFzZUZvbnQgL0hlbHZldGljYQovRW5jb2RpbmcgL1dpbkFuc2lFbmNvZGluZwo+PgplbmRvYmoKCjYgMCBvYmoKPDwKL0ZpbHRlciAvRmxhdGVEZWNvZGUKL0xlbmd0aCAxMjYKPj4Kc3RyZWFtCnicHYoxCgJBDEX7nCK1ICaZTDIDYqHOYmEj5AIiq6xooYjnd1w+PHi8/4JtAOF/7xusDuPjO36my3npVIsW8lKRM8YVRDGOwPOVMQlmIownrNWsWnLtHKwZ204os7KQ7btVa73luTRLloVcLDvZ4OK6wbhDLKAFnOAH8YkfBgplbmRzdHJlYW0KZW5kb2JqCgp4cmVmCjAgNwowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTYgMDAwMDAgbiAKMDAwMDAwMDA3NiAwMDAwMCBuIAowMDAwMDAwMTI2IDAwMDAwIG4gCjAwMDAwMDA1OTYgMDAwMDAgbiAKMDAwMDAwMDc5NyAwMDAwMCBuIAowMDAwMDAwODk1IDAwMDAwIG4gCgp0cmFpbGVyCjw8Ci9TaXplIDcKL1Jvb3QgMiAwIFIKL0luZm8gMyAwIFIKPj4KCnN0YXJ0eHJlZgoxMDk0CiUlRU9G','base64')),
 packed=new Uint8Array(Buffer.from('JVBERi0xLjcKJYGBgYEKCjYgMCBvYmoKPDwKL0ZpbHRlciAvRmxhdGVEZWNvZGUKL0xlbmd0aCAxMjYKPj4Kc3RyZWFtCnicHYoxCgJBDEX7nCK1ICaZTDIDYqHOYmEj5AIiq6xooYjnd1w+PHi8/4JtAOF/7xusDuPjO36my3npVIsW8lKRM8YVRDGOwPOVMQlmIownrNWsWnLtHKwZ204os7KQ7btVa73luTRLloVcLDvZ4OK6wbhDLKAFnOAH8YkfBgplbmRzdHJlYW0KZW5kb2JqCgo3IDAgb2JqCjw8Ci9GaWx0ZXIgL0ZsYXRlRGVjb2RlCi9UeXBlIC9PYmpTdG0KL04gNQovRmlyc3QgMjYKL0xlbmd0aCAzNjgKPj4Kc3RyZWFtCnic1VLfS8MwEH7PX3GP+uCSpj/Syhhsa6sg4tgERfGha8OojETaVOZ/713bOfYgPkv5SO7uu+RL7/NAgIQgAB9UDAGEvoQQlKdgOmX88etDA18VO90yfldXLbwiR8Aa3hhf2s448Nhsxk7cZeGKvd2xoQk8Ih8Zq8ZWXakbmOZZnguhhBBRgIiEkCmuS0SCkBhjTca4R6hgBOaUL4Q/x1o+IFJDD9V7bjj2Z7giNyJOOnCDeIh/7qW7suEM+ZeeZMb4va3Swmm4SK+lkJEnZeAlMgrlyyX+jkYXzv7fx/X6a2t+feHZnGm8NORGkwf6KfO1bm3XlDh24uUWK7S51ftP7eqyuFIiiVGnihP02GgM/vywfddlT6UwO7ibjSMNQ4Jy97qqi4U9oPsEfmESTmQMceBN8CR04twY68ibvSuNQ00URaNTz4STLMY33db1ISU9xhdFq3vBJ7UoxZS2qs0O+FNt5qatjwk68Rui8Mc6CmVuZHN0cmVhbQplbmRvYmoKCjggMCBvYmoKPDwKL1NpemUgOQovUm9vdCAyIDAgUgovSW5mbyAzIDAgUgovRmlsdGVyIC9GbGF0ZURlY29kZQovVHlwZSAvWFJlZgovTGVuZ3RoIDQyCi9XIFsgMSAyIDIgXQovSW5kZXggWyAwIDkgXQo+PgpzdHJlYW0KeJxjYGD4/5+JgZ2BAUQwgggmEMEMIlgYGQQYGBgZrgMJprUMDABiYQPPCmVuZHN0cmVhbQplbmRvYmoKCnN0YXJ0eHJlZgo2ODUKJSVFT0Y=','base64')),
 encrypted=new Uint8Array(Buffer.from('JVBERi0xLjcKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgPDQzZGE1YTI1MTc+Cj4+CmVuZG9iagoyIDAgb2JqCjw8Ci9UeXBlIC9QYWdlcwovQ291bnQgMQovS2lkcyBbIDQgMCBSIF0KPj4KZW5kb2JqCjMgMCBvYmoKPDwKL1R5cGUgL0NhdGFsb2cKL1BhZ2VzIDIgMCBSCj4+CmVuZG9iago0IDAgb2JqCjw8Ci9UeXBlIC9QYWdlCi9SZXNvdXJjZXMgPDwKL0ZvbnQgPDwKL0hlbHZldGljYS03MDk4NDgwNzg5IDUgMCBSCj4+Ci9YT2JqZWN0IDw8Cj4+Ci9FeHRHU3RhdGUgPDwKPj4KPj4KL01lZGlhQm94IFsgMCAwIDU5NS4yOCA4NDEuODkgXQovQW5ub3RzIFsgXQovQ29udGVudHMgWyA2IDAgUiBdCi9QYXJlbnQgMiAwIFIKPj4KZW5kb2JqCjUgMCBvYmoKPDwKL1R5cGUgL0ZvbnQKL1N1YnR5cGUgL1R5cGUxCi9CYXNlRm9udCAvSGVsdmV0aWNhCi9FbmNvZGluZyAvV2luQW5zaUVuY29kaW5nCj4+CmVuZG9iago2IDAgb2JqCjw8Ci9GaWx0ZXIgL0ZsYXRlRGVjb2RlCi9MZW5ndGggMTI2Cj4+CnN0cmVhbQruj3pA1OqwHyxkWiyqdajxtwznHiESzALZ2dPpxcouWuqo9rVSFbDJ2eA3U3kYglK0ABq2eeqsNYMy39l8d+P5Cn0aMGrd/4sMJ+TE6JFr8Kzz7a0eWPX63meIpGfPzm7fxTGYEIa5CZeJwkjmQEXoEqzozJ+EkJrcI2uCiqcKZW5kc3RyZWFtCmVuZG9iago3IDAgb2JqCjw8Ci9WIDIKL1IgMwovTGVuZ3RoIDEyOAovUCA0Mjk0OTY3MjkyCi9GaWx0ZXIgL1N0YW5kYXJkCi9PIDxjOTRiZmU2NjBhNDZiM2Y5ZDc1Y2JjMGRkMTBkODU1N2M2NjdjNjE5Y2Q2MDc2MWE4N2I0NmE5YWMwODRlNTY2PgovVSA8MjEyZWY1MWQ1Y2NlMzAxYjYzY2FmZWNmNjU1YTA2M2UyOGJmNGU1ZTRlNzU4YTQxNjQwMDRlNTZmZmZhMDEwOD4KPj4KZW5kb2JqCnhyZWYKMCA4CjAwMDAwMDAwMDAgNjU1MzUgZiAKMDAwMDAwMDAxNSAwMDAwMCBuIAowMDAwMDAwMDU5IDAwMDAwIG4gCjAwMDAwMDAxMTggMDAwMDAgbiAKMDAwMDAwMDE2NyAwMDAwMCBuIAowMDAwMDAwMzY3IDAwMDAwIG4gCjAwMDAwMDA0NjQgMDAwMDAgbiAKMDAwMDAwMDY2MiAwMDAwMCBuIAp0cmFpbGVyCjw8Ci9TaXplIDgKL1Jvb3QgMyAwIFIKL0luZm8gMSAwIFIKL0lEIFsgPDMwMzgzMDY1MzEzMzYyMzMzMDM3MzYzMzYyMzQ2NjM1NjM2NjMzNjY2MjYyMzEzODM1NjY2MjMxMzgzNTM1Mzc+IDwzMDM4MzA2NTMxMzM2MjMzMzAzNzM2MzM2MjM0NjYzNTYzNjYzMzY2NjI2MjMxMzgzNTY2NjIzMTM4MzUzNTM3PiBdCi9FbmNyeXB0IDcgMCBSCj4+CnN0YXJ0eHJlZgo4NzcKJSVFT0YK','base64')),
 digest=await hash(normal);
const empty=new TextEncoder().encode('%PDF-1.7\nxref\ntrailer\nstartxref\n9\n%%EOF\n');
const trunc=normal.slice(0,normal.length-20),garbage=new TextEncoder().encode('fake');
for(const [name,b,w] of [['classic xref',normal,true],['compressed object/xref stream',packed,true],['truncated',trunc,false],['empty wrapper',empty,false],['not PDF',garbage,false],['password-protected PDF',encrypted,false],['10MB excess',new Uint8Array(10*1024*1024+1),false]]){assert.equal(await validatePdf(b),w,name);pass.push('Parser: '+name);}
let objects=new Map(),writes=0,reads=0,records=new Map([[cert,{id:cert,org_id:org,inspection_id:'old'}]]),recordWrites=0,revokeAfterBody=false,user=A,assigned=true,isManager=true,completed=true,allowCert=true,verified=true,storeError=false;
const res=(status,data)=>Response.json(data,{status});
const inspection='44444444-4444-4444-8444-444444444444';
const idFor=async bytes=>{
 const sha=await hash(bytes),hex=Buffer.from(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(['pc360-certificate-v1',org,inspection,sha].join('/')))).subarray(0,16);
 hex[6]=(hex[6]&15)|128;hex[8]=(hex[8]&63)|128;const s=hex.toString('hex');
 return [s.slice(0,8),s.slice(8,12),s.slice(12,16),s.slice(16,20),s.slice(20)].join('-')
};
const newId=await idFor(normal),newPath=org+'/'+newId+'.pdf';
const send=async(url,opts={})=>{
 assert.equal(new URL(url).origin,'https://fixture.supabase.co');
 const u=new URL(url);
 if(u.pathname==='/auth/v1/user'){assert.equal(opts.headers.authorization,'Bearer test-token');return res(200,{id:user,email_confirmed_at:verified?'now':null,is_anonymous:false});}
 if(u.pathname.startsWith('/rest/v1/')){
  assert.equal(opts.headers.authorization,'Bearer test-token');reads++;
  if(u.pathname.endsWith('pc360_business_job_assignments'))return res(200,assigned&&user===A&&u.searchParams.get('job_id')==='eq.'+job&&(!revokeAfterBody||reads<=2)?[{job_id:job}]:[]);
  if(u.pathname.endsWith('pc360_business_jobs'))return res(200,completed?[{id:job}]:[]);
  if(u.pathname.endsWith('pc360_business_members'))return res(200,isManager&&user===A&&u.searchParams.get('org_id')==='eq.'+org?[{org_id:org}]:[]);
  if(u.pathname.endsWith('pc360_business_inspections'))return res(200,allowCert&&u.searchParams.get('id')==='eq.'+inspection&&u.searchParams.get('org_id')==='eq.'+org?[{id:inspection}]:[]);
  if(u.pathname.endsWith('pc360_business_certificates')){
   if(opts.method==='POST'){recordWrites++;const row=JSON.parse(opts.body);if(records.has(row.id))return res(409,{});records.set(row.id,row);return res(201,{})}
   const row=records.get(u.searchParams.get('id')?.slice(3));
   return res(200,allowCert&&row&&u.searchParams.get('org_id')==='eq.'+row.org_id&&(!u.searchParams.has('inspection_id')||u.searchParams.get('inspection_id')==='eq.'+row.inspection_id)?[{id:row.id}]:[]);
  }
  throw Error('unexpected '+u.pathname)
 }
 if(u.pathname.includes('/storage/v1/object/authenticated/')){
  assert.equal(opts.headers.authorization,'Bearer test-token');const p=u.pathname.split('/pc360-business-certificates/')[1],obj=objects.get(p);
  if(!obj)return res(404,{});return new Response(obj.bytes,{status:200});
 }
 assert.equal(opts.method,'POST');assert.equal(opts.headers.authorization,'Bearer mock-service-role');assert.equal(opts.headers['x-upsert'],'false');writes++;
 if(storeError)return res(500,{error:'down'});
 const p=u.pathname.split('/pc360-business-certificates/')[1],meta=JSON.parse(opts.body.get('metadata')),buf=new Uint8Array(await opts.body.get('file').arrayBuffer());
 assert.equal(meta.sha256,await hash(buf));assert.equal(meta.validated,'pc360-pdf-1');
 if(objects.has(p))return res(409,{error:'Duplicate'});
 objects.set(p,{bytes:buf,meta});return res(200,{});
};
const req=(bytes,path,headers={})=>new Request('https://fixture.supabase.co/functions/v1/pc360-commercial-pdf',{method:'POST',headers:{'authorization':'Bearer test-token','content-type':'application/pdf','x-pc360-path':path,'x-pc360-title':encodeURIComponent('Fictional QA'),origin:'https://propertycare360-commercial.onrender.com',...headers},body:bytes});
const path='job-reports/'+job+'/'+digest+'.pdf',certPath=org+'/'+cert+'.pdf';
const call=async(bytes,key=path,headers={})=>{reads=0;return await handlePdf(req(bytes,key,headers),env,send,validatePdf)};
const check=async(name,bytes,key,code,expectedWrites,headers={})=>{const before=writes,r=await call(bytes,key,headers);assert.equal(r.status,code,name);assert.equal(writes-before,expectedWrites,name+' storage calls');pass.push('Handler: '+name);};
await check('damaged PDF rejected before storage',trunc,path,422,0);
await check('empty wrapper rejected before storage',empty,path,422,0);
await check('valid PDF wrong digest rejected',normal,'job-reports/'+job+'/'+'0'.repeat(64)+'.pdf',422,0);
await check('non-PDF MIME rejected',normal,path,415,0,{'content-type':'image/png'});
await check('untrusted origin',normal,path,403,0,{origin:'https://other.invalid'});
await check('oversize header',normal,path,413,0,{'content-length':String(10*1024*1024+1)});
await check('oversize streamed byte count',new Uint8Array(10*1024*1024+1),path,413,0);
await check('invalid path',normal,'../foo.pdf',400,0);
assigned=false;await check('unassigned engineer',normal,path,403,0);assigned=true;
user=B;await check('different engineer/site',normal,path,403,0);user=A;
completed=false;await check('incomplete job denied',normal,path,403,0);completed=true;
verified=false;await check('unverified account',normal,path,403,0);verified=true;
revokeAfterBody=true;await check('assignment withdrawn during upload',normal,path,403,0);revokeAfterBody=false;
await check('valid assigned job stored once',normal,path,201,1);assert.equal(objects.size,1);assert.deepEqual(objects.get(path).bytes,normal);
await check('interrupted retry same immutable path',normal,path,200,1);assert.equal(objects.size,1);assert.deepEqual(objects.get(path).bytes,normal);
await check('certificate damage rejected without storage',trunc,certPath,422,0);assert.equal(objects.size,1);
isManager=false;await check('nonmanager certificate denied',normal,certPath,403,0);isManager=true;
allowCert=false;await check('cross-site certificate denied',normal,certPath,403,0);allowCert=true;
storeError=true;await check('storage failure not claimed as saved',normal,certPath,502,1);assert.equal(objects.size,1);storeError=false;
await check('manager valid certificate bytes unchanged',normal,certPath,201,1);assert.deepEqual(objects.get(certPath).bytes,normal);assert.equal(objects.size,2);
await check('existing certificate retry without replacement',packed,certPath,409,1);assert.deepEqual(objects.get(certPath).bytes,normal);assert.equal(objects.size,2);
const newHeaders={'x-pc360-inspection':inspection};
const beforeRecords=recordWrites;
await check('new certificate invalid bytes create no record or object',trunc,newPath,422,0,newHeaders);assert.equal(recordWrites,beforeRecords);assert.equal(objects.size,2);
await check('new certificate wrong reference rejected',normal,certPath,422,0,newHeaders);assert.equal(recordWrites,beforeRecords);
await check('new certificate with cross-site inspection denied',normal,newPath,403,0,{'x-pc360-inspection':'55555555-5555-4555-8555-555555555555'});assert.equal(recordWrites,beforeRecords);
await check('new certificate validated then inserted once',normal,newPath,201,1,newHeaders);assert.equal(recordWrites,beforeRecords+1);assert.equal(records.get(newId).inspection_id,inspection);assert.equal(objects.size,3);
await check('new certificate repeated same bytes reuses record',normal,newPath,200,1,newHeaders);assert.equal(recordWrites,beforeRecords+1);assert.equal(objects.size,3);
const preflight=new Request('https://fixture.supabase.co/functions/v1/pc360-commercial-pdf',{method:'OPTIONS',headers:{origin:'https://propertycare360-commercial.onrender.com'}});
assert.equal((await handlePdf(preflight,env,send,validatePdf)).status,204);pass.push('Handler: configured CORS preflight');
assert.equal((await handlePdf(preflight,n=>n==='SUPABASE_SERVICE_ROLE_KEY'?undefined:env(n),send,validatePdf)).status,503);pass.push('Handler: missing Storage credential fails preflight closed');
console.log(pass.join('\n'));console.log(pass.length+' checks passed');
