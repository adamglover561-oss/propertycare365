const {stripTypeScriptTypes}=require('node:module'), vm=require('node:vm'), fs=require('node:fs'), assert=require('node:assert/strict');
const source=stripTypeScriptTypes(fs.readFileSync(process.argv[2]||'supabase/functions/pc360-commercial-production-notifications/index.ts','utf8'));
const site='https://propertycare360-commercial.onrender.com', dummy='01234567-0000-4000-8000-111111111111';
async function check(kind,n){
 const calls=[],sent=[];let handler;
 const run={Deno:{serve:cb=>handler=cb,env:{get:k=>k==='SUPABASE_URL'?'https://banoyvyvkbnpbkwktoyo.supabase.co':'mock'}},Response,AbortSignal,fetch:async(url,opt)=>{
  calls.push(url.split('/').at(-1));
  if(url.endsWith('/emails')){sent.push(JSON.parse(opt.body));return Response.json({id:dummy})}
  if(url.endsWith('/pc360_prod_notify_claim'))return Response.json([{kind,site_url:site,id:dummy,event_id:dummy,lease:dummy,recipient:'qa@example.invalid'}]);
  if(url.endsWith('/pc360_prod_invite_labels'))return Response.json(!n?null:{company:'Cornwall\nQA',sites:Array.from({length:n},(_,i)=>'Lodge '+(i+1))});
  if(url.endsWith('/pc360_prod_notify_finish'))return Response.json(true);
  throw Error('unknown service');
 }};
 vm.runInNewContext(source,run);
 const res=await handler(new Request('https://example.invalid',{method:'POST',headers:{'x-pc360-worker-token':'a'.repeat(72)}}));
 assert.equal(res.status,200);
 assert.equal(sent.length,kind==='invitation'&&!n?0:1);
 if(sent[0]){
  const {subject,text}=sent[0];assert.doesNotMatch(subject,/[\r\n]/);
  if(kind==='invitation'){
   assert.match(subject,/Cornwall QA/);assert.ok(text.includes('Lodge '+n));
   assert.equal((text.match(/#invite=/g)||[]).length,1);
   assert.equal((text.match(/• Lodge/g)||[]).length,n);
  }else{
   assert.ok(!calls.includes('pc360_prod_invite_labels'));assert.doesNotMatch(text,/#invite=/);
   assert.match(subject,kind==='fault'?/maintenance request/:/business registration/);
  }
 }
 assert.equal(calls.at(-1),'pc360_prod_notify_finish');
 console.log('PASS',kind,n);
}
(async()=>{for(const n of [1,2,50,100,0])await check('invitation',n);await check('fault',0);await check('registration',0)})().catch(e=>{console.error(e);process.exitCode=1});
