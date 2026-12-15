const {stripTypeScriptTypes}=require('node:module'), vm=require('node:vm'), fs=require('node:fs'), assert=require('node:assert/strict');
const source=stripTypeScriptTypes(fs.readFileSync(process.argv[2]||'supabase/functions/pc360-commercial-production-notifications/index.ts','utf8'));
const site='https://propertycare360-commercial.onrender.com', dummy='01234567-0000-4000-8000-111111111111';
async function check(kind,n,opts={}){
 const calls=[],sent=[],finished=[],keys=[];let handler,remaining=opts.count??1;
 const run={setTimeout:cb=>cb(),Deno:{serve:cb=>handler=cb,env:{get:k=>k==='SUPABASE_URL'?'https://banoyvyvkbnpbkwktoyo.supabase.co':'mock'}},Response,AbortSignal,fetch:async(url,opt)=>{
  calls.push(url.split('/').at(-1));
  if(url.endsWith('/emails')){sent.push(JSON.parse(opt.body));keys.push(opt.headers['Idempotency-Key']);
   if(opts.timeout)throw Error('simulated timeout');
   if(opts.raw)return new Response('Too many requests',{status:429});
   if(opts.status)return Response.json({name:opts.name},{status:opts.status,headers:{'retry-after':opts.after??'135'}});
   return Response.json({id:dummy},{headers:{'x-resend-daily-quota':'54','x-resend-monthly-quota':'200'}})}
  if(url.endsWith('/pc360_prod_notify_claim'))return Response.json(remaining-->0?[{kind,site_url:site,id:dummy.slice(0,-2)+String(remaining).padStart(2,'0'),event_id:dummy,lease:dummy,recipient:'qa@example.invalid'}]:[]);
  if(url.endsWith('/pc360_prod_invite_labels'))return Response.json(!n?null:{company:'Cornwall\nQA',sites:Array.from({length:n},(_,i)=>'Lodge '+(i+1))});
  if(url.endsWith('/pc360_prod_notify_settle')){finished.push(JSON.parse(opt.body));return Response.json(true);}
  throw Error('unknown service');
 }};
 vm.runInNewContext(source,run);
 const res=await handler(new Request('https://example.invalid',{method:'POST',headers:{'x-pc360-worker-token':'a'.repeat(72)}}));
 assert.equal(res.status,200);
 assert.equal(sent.length,kind==='invitation'&&!n?0:opts.expected??1);
 assert.equal(finished.length,opts.expected??1);
 assert.equal(new Set(finished.map(f=>f.p_id)).size,finished.length);
 assert.equal(finished[0].p_state,opts.state??(kind==='invitation'&&!n?'provider_unknown':'provider_accepted'));
 if(opts.retry){assert.equal(finished[0].p_retry_reason,opts.retry);assert.equal(finished[0].p_retry_seconds,Object.hasOwn(opts,'seconds')?opts.seconds:135)}
 if(finished[0].p_state==='provider_accepted'){assert.equal(finished[0].p_used_day,54);assert.equal(finished[0].p_used_month,200)}
 if(sent[0]){
  const {subject,text}=sent[0];assert.doesNotMatch(subject,/[\r\n]/);
  if(kind==='fault'){
   assert.deepEqual(sent[0].to,['qa@example.invalid']);
   assert.ok(text.includes('Reference: '+dummy));assert.ok(text.includes(site+'/'));
   assert.equal(keys[0],'pc360-commercial-prod-'+finished[0].p_id);
  }
  if(kind==='invitation'){
   assert.match(subject,/Cornwall QA/);assert.ok(text.includes('Lodge '+n));
   assert.equal((text.match(/#invite=/g)||[]).length,1);
   assert.equal((text.match(/• Lodge/g)||[]).length,n);
  }else{
   assert.ok(!calls.includes('pc360_prod_invite_labels'));assert.doesNotMatch(text,/#invite=/);
   if(kind==='fault'||kind==='registration')assert.match(subject,kind==='fault'?/maintenance request/:/business registration/);
   else {
    assert.match(subject,/^Property Care 360/);
    assert.ok(text.includes(site+(kind==='escalation'?'/':'/?customer=1')));
    if(kind==='escalation')assert.match(text,/15 minutes/);
    if(['booking','change','completion','escalation'].includes(kind))assert.ok(text.includes(dummy));
   }
  }
 }
 assert.equal(calls.at(-1),kind==='invitation'&&finished.at(-1).p_state==='provider_accepted'&&finished.length<5?'pc360_prod_notify_claim':'pc360_prod_notify_settle');
 assert.equal(calls.filter(c=>c==='pc360_prod_notify_settle').length,finished.length);
 console.log('PASS',kind,n,finished[0].p_state,opts.retry??'',sent.length);
}
(async()=>{for(const n of [1,2,50,100,0])await check('invitation',n);await check('fault',0);await check('registration',0);
 await check('invitation',1,{count:11,expected:5});
 for(const [name,retry] of [['rate_limit_exceeded','rate'],['daily_quota_exceeded','daily'],['monthly_quota_exceeded','monthly']])
  await check('invitation',1,{count:2,status:429,state:'deferred',name,retry});
 await check('invitation',3,{count:2,status:422,state:'provider_rejected'});
 await check('invitation',3,{count:2,timeout:true,state:'provider_unknown'});
 for(const [name,retry] of [['rate_limit_exceeded','rate'],['daily_quota_exceeded','daily'],['monthly_quota_exceeded','monthly']])
  await check('fault',0,{count:2,status:429,state:'deferred',name,retry});
 await check('fault',0,{raw:true,state:'deferred',retry:'rate',seconds:null});
 await check('fault',0,{status:429,state:'deferred',retry:'rate',after:'Sun, 06 Nov 1994 08:49:37 GMT',seconds:0});
 await check('fault',0,{status:422,state:'provider_rejected'});
 await check('fault',0,{status:500,state:'provider_unknown'});
 await check('fault',0,{timeout:true,state:'provider_unknown'});
 for(const t of ['change','booking','completion','monthly','reminder','escalation']){
  await check(t,0);await check(t,0,{status:429,state:'deferred',retry:'rate'});
 }
 await check('registration',0,{status:429,state:'provider_rejected'});
})().catch(e=>{console.error(e);process.exitCode=1});
