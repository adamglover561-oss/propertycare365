// Run with Playwright installed, with its WebKit and Chromium browsers.
// From the repository root after building mobile, use:
//   node mobile/test/domestic-handoff.test.cjs ios mobile/ios/App/App/public
//   node mobile/test/domestic-handoff.test.cjs android /path/to/extracted-apk/assets/public
// Pass mobile/dist as the second argument to test a web bundle alone.
// All requests are intercepted locally. No real accounts or credentials are used.
if(!['ios','android'].includes(process.argv[2])||!process.argv[3])throw Error("Expected ios or android followed by the web asset directory");
const {webkit,chromium}=require('playwright'),fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const ios=process.argv[2]==='ios';
const hardened=true;
const source=path.resolve(process.argv[3]);
const dest=ios?'https://propertycare360-commercial.onrender.com/?customer=1':'https://play.google.com/store/apps/details?id=uk.co.propertycare360.commercial';
const sizes=[[320,568],[375,667],[390,844],[430,932],[844,390]];
const fixtureUser={id:'00000000-0000-0000-0000-000000000011',aud:'authenticated',email:'sample@example.invalid',role:'authenticated',user_metadata:{full_name:'Sample User'},app_metadata:{provider:'email'},created_at:new Date().toISOString()};
const fixtureSession={user:fixtureUser,token_type:'bearer',expires_in:3600,expires_at:Math.floor(Date.now()/1000)+3600,access_token:'mock-only',refresh_token:'mock-only'};
const fakeCustomer={id:'00000000-0000-0000-0000-000000000022',user_id:fixtureUser.id,full_name:'Sample User',email:fixtureUser.email};
const remote=[],events=[],errors=[],dialogs=[];
const safeHeaders={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Methods':'OPTIONS,GET,POST,HEAD','Access-Control-Allow-Headers':'*','Access-Control-Expose-Headers':'*'};
async function handle(r) {
 const req=r.request(), url=new URL(req.url());
 if(url.origin==='https://localhost'&&req.method()==='GET') {
  const f=path.join(source,url.pathname==='/'?'index.html':url.pathname);
  if(!f.startsWith(source+'/')||!fs.existsSync(f))return r.fulfill({status:404,body:''});
  return r.fulfill({path:f});
 }
 if(url.hostname.endsWith('.supabase.co')){
  if(req.method()==='OPTIONS')return r.fulfill({status:200,headers:{...safeHeaders,'Access-Control-Allow-Headers':req.headers()['access-control-request-headers']||'*'},body:''});
  events.push(req.method()+' '+url.pathname);
  const answer=json=>r.fulfill({status:200,json,headers:safeHeaders});
  if(req.method()==='POST'&&url.pathname==='/auth/v1/token')return answer(fixtureSession);
  if(req.method()==='POST'&&url.pathname==='/auth/v1/logout')return answer({});
  if(req.method()==='GET'&&url.pathname==='/auth/v1/user')return answer(fixtureUser);
  if(req.method()==='GET'&&url.pathname==='/rest/v1/customers')return answer(req.headers().accept?.includes('vnd.pgrst.object')?fakeCustomer:[fakeCustomer]);
  if(req.method()==='GET'&&/^\/rest\/v1\/(properties|subscriptions|property_cover|plans|jobs|reports|billing_records|membership_callout_balances)$/.test(url.pathname))return answer([]);
 }
 remote.push(req.method()+' '+url.pathname);
 return r.abort();
}
(async()=>{
 const browser=ios?await webkit.launch():await chromium.launch({executablePath:process.env.CHROMIUM_BIN});
 try{
 const c=await browser.newContext({hasTouch:true,isMobile:true,viewport:{width:320,height:568},locale:'en-GB',serviceWorkers:'block'});
 await c.route('**/*',handle);
 await c.addInitScript((isIOS)=>{
 if(isIOS)Object.defineProperty(window,'webkit',{value:{messageHandlers:{bridge:{}}}});else window.androidBridge={};
 window.opened=[];window.cb={};
 window.Capacitor={
  PluginHeaders:[{name:'App',methods:[{name:'addListener'}]},{name:'LocalNotifications',methods:[{name:'getPending',rtype:'promise'},{name:'addListener'}]},{name:'Browser',methods:[{name:'open',rtype:'promise'}]}],
  nativeCallback:(plugin,method,args,fn)=>{window.cb[args.eventName]=fn;return 1},
  nativePromise:async (plugin,method,args)=>{
   if(plugin==='Browser'&&method==='open'){window.opened.push(args);return {}}
   if(plugin==='LocalNotifications'&&method==='getPending')return {notifications:[]};
   throw Error('Unexpected mock call '+plugin+'.'+method);
  }
 };
 },ios);
 const p=await c.newPage();p.setDefaultTimeout(8000);
 p.on('pageerror',e=>errors.push(e.message.slice(0,100)));
 p.on('dialog',async d=>{dialogs.push(d.message().slice(0,150));await d.dismiss()});
 const load=async(q='')=>{await p.goto('https://localhost/'+q);await p.waitForFunction(()=>typeof window.cb.appStateChange==='function');await p.locator('#signInForm').waitFor()};
 const link=p.locator('.pc-services a'); await load();
 assert.equal(await link.count(),1);assert.equal(await link.getAttribute('href'),dest);
 await p.locator('#loginEmail').fill('sample@example.invalid');await p.locator('#loginPassword').fill('test-fixture');
 let counter=0;
 for (const [width,height] of sizes) {
  await p.setViewportSize({width,height});await p.evaluate(()=>{document.activeElement.blur();scrollTo(0,0)});
  for(const mode of ['In','Up']) {
   await p.locator('#sign'+mode+'Tab').click();
   if(mode==='In'){await p.locator('#loginPassword').fill('test-fixture')}
   if(mode==='Up'){await p.locator('#signupEmail').fill('sign-up@example.invalid');await p.locator('#signupPassword').fill('sign-up-sample')}
   await p.evaluate(()=>{document.activeElement.blur();scrollTo(0,0)});
   const metrics=await link.evaluate(a=>{const b=a.getBoundingClientRect();return {target:b.height>=44&&b.width>=44,inView:b.top>=0&&b.bottom<=innerHeight&&b.left>=0&&b.right<=innerWidth,accessible:a.contains(document.elementFromPoint(b.left+b.width/2,b.top+b.height/2)),overflow:document.documentElement.scrollWidth>innerWidth+1}});
   assert.deepEqual(metrics,{target:true,inView:true,accessible:true,overflow:false});
   await link.tap();counter++;
   await p.waitForFunction(num=>window.opened.length>=num,counter);
   assert.deepEqual(await p.evaluate(()=>window.opened.at(-1)),{url:dest});
   await p.evaluate(()=>{window.cb.appStateChange({isActive:false});window.cb.appStateChange({isActive:true})});
   assert(await p.locator('#sign'+mode+'Form').isVisible());
   assert.equal(p.url(),'https://localhost/');
   if(hardened)assert(await p.evaluate(()=>[...document.querySelectorAll('#authView input[type="password"]')].every(x=>!x.value)));
   assert.equal(events.length,0);assert.equal(remote.length,0);
  }
  console.log('PASS',process.argv[2],width,height,'login + signup, 44px, exact URL, return, no submission');
 }
 const pw=await p.evaluate(()=>[!!document.querySelector('#loginPassword').value,!!document.querySelector('#signupPassword').value]);
 console.log('Form credential values retained on return (login, signup)',pw);if(hardened)assert.deepEqual(pw,[false,false]);
 assert.equal(await p.evaluate(()=>window.opened.length),counter);
 await p.setViewportSize({width:390,height:844});
 await load('?ref=qr_print&utm_campaign=Winter26&units=99&partner=Private&email=dummy%40example.invalid&session=private&customer_id=hidden');
 await link.tap();await p.waitForFunction(()=>window.opened.length>0);
 const result=await p.evaluate(()=>window.opened[0].url);const u=new URL(result);if(ios){assert.equal(u.origin+u.pathname,new URL(dest).origin+'/');
 assert.deepEqual(u.searchParams.get('customer'),'1');
 assert(Array.from(u.searchParams.keys()).every(k=>['customer','ref','utm_campaign'].includes(k)));}
 else assert.equal(result,dest); // No customer identifiers or campaign parameters cross into the store.
 console.log('PASS campaign handoff keys',Array.from(u.searchParams.keys()).join(','));
 assert.equal(remote.length,0);
 await load();await p.locator('#loginEmail').fill('sample@example.invalid');await p.locator('#loginPassword').fill('test-fixture');await p.locator('#signInForm button[type=submit]').tap();
 await p.locator('#appView').waitFor();await p.waitForFunction(()=>document.getElementById('authView').classList.contains('hidden'));
 await p.waitForTimeout(300);
 assert(!await link.isVisible());assert(await p.locator('#logoutBtn').isVisible());if(hardened)await link.evaluate(el=>el.click());
 assert(events.includes('GET /rest/v1/customers'));assert(events.includes('GET /rest/v1/properties'));
 await p.evaluate(()=>{window.cb.appStateChange({isActive:false});window.cb.appStateChange({isActive:true})});await p.waitForTimeout(300);
 assert(!await link.isVisible());assert.equal(await p.evaluate(()=>window.opened.length),0);
 await p.reload();await p.locator('#appView').waitFor();await p.waitForTimeout(250);assert(!await link.isVisible());
 assert.equal(events.filter(e=>e==='POST /auth/v1/token').length,1);
 console.log('PASS signed-in link hidden on login, background/resume and restored session');
 await p.locator('#logoutBtn').tap();await p.waitForLoadState('load');await p.waitForFunction(()=>!Object.keys(localStorage).some(k=>k.endsWith('-auth-token')));await p.locator('#signInForm').waitFor();
 await p.waitForFunction(()=>typeof window.cb.appStateChange==='function');assert(await link.isVisible());await link.tap();await p.waitForFunction(()=>window.opened.length===1);assert.deepEqual(await p.evaluate(()=>window.opened[0]),{url:dest});
 assert.equal(events.filter(e=>e==='POST /auth/v1/logout').length,1);
 assert.deepEqual(errors,[]);assert.deepEqual(remote,[]);assert.deepEqual(dialogs,[]);
 console.log('PASS sign-out recovery, no cross-service state, no network, no unexpected requests or JS errors. All authentication and device bridges mocked.');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message.slice(0,850),e.stack.split('\n').slice(-4),{errors,dialogs,remote,events:events.slice(0,13)});process.exitCode=1});
