import {strict as assert} from 'node:assert';
import fs from 'node:fs';
import vm from 'node:vm';
import {createHash,randomUUID} from 'node:crypto';
const source=fs.readFileSync('public/commercial-production-admin/index.html','utf8');
function take(start,end){const i=source.indexOf(start),j=source.indexOf(end,i+1);assert(i>=0&&j>i);return source.slice(i,j)}
const org=randomUUID(),id=randomUUID(),inspection=randomUUID();
const bytes=Buffer.from('independent test content'),sha=createHash('sha256').update(bytes).digest('hex');
let digest=sha,mode='stored',count=0;
const client={functions:{async invoke(name,{body,headers}){
 assert.equal(name,'pc360-commercial-pdf');
 assert.equal(headers['Content-Type'],undefined);assert.equal(headers['x-pc360-path'],org+'/'+id+'.pdf');
 assert.equal(headers['x-pc360-inspection'],inspection);assert.equal(decodeURIComponent(headers['x-pc360-title']),'QA – Test');
 assert.equal(body.type,'application/pdf');assert.deepEqual(Buffer.from(await body.arrayBuffer()),bytes);
 count++;
 return mode==='bad'?{error:{context:{async json(){return {code:'incomplete_pdf'}}}}}:{data:{code:mode}};
}}};
const call=async(n,p)=>{assert.equal(n,'pc360_commercial_pdf_digest');assert.equal(p.p_file,org+'/'+id+'.pdf');if(digest==='offline')throw Error();return digest};
const api=vm.runInNewContext(take('async function reportFingerprint','function jobReportPath')+take('function certificatePath','async function loadCertificates')+';({certificateBytesMatch,certificateReference,uploadCertificateFile})',{crypto,TextEncoder,call,client,validateCertificatePdf:async()=>{}});
const original=new Blob([bytes]);
assert(await api.certificateBytesMatch(org,id,original));
assert(!await api.certificateBytesMatch(org,id,new Blob(['different'])));
for(digest of ['offline',null,'','0'.repeat(64)])assert(!await api.certificateBytesMatch(org,id,original));
const ref=await api.certificateReference(org,inspection,original);
assert.equal(ref,await api.certificateReference(org,inspection,original));
assert.notEqual(ref,await api.certificateReference(org,randomUUID(),original));
for(mode of ['stored','already_stored','bad']){
 const r=api.uploadCertificateFile(org,id,original,'QA – Test',inspection);
 if(mode==='bad')await assert.rejects(r,/password-protected/);else assert.equal(await r,mode);
}
assert.equal(count,3);
assert(source.includes('await certificateBytesMatch(org,item.id,blob)'));
assert(!/\.from\((?:jobReportBucket|'pc360-business-certificates')\)\.upload/.test(source));
console.log('PASS original, substitution, missing digest, outage, reference, binary, retry and rejection');
