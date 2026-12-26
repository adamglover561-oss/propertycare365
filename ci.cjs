const {chromium,webkit}=require('playwright'),fs=require('fs'),assert=require('node:assert/strict');
const home='https://propertycare360.co.uk',cw='https://commercial.propertycare360.co.uk',portal='https://propertycare360-commercial.onrender.com'
const maps={[home]:'release/4/public',[cw]:'release/0/public/commercial-website',[portal]:'sources/1/public/commercial-production-admin'};
const authStub=`export function createClient(){return {auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange(){},signUp:async data=>{window.signup=data;return {data:{session:null}}}},rpc:async()=>({data:true}),from:table=>({insert:async data=>{window.pending=data;window.writes=(window.writes||0)+1;return {error:window.fail?Error('test'):null}},update:data=>({eq:()=>({select:()=>({single:async()=>({data:{id:'example'}})})})})})}}`
const domesticHook=`
window.testStart=async (fuel,extra,duplicate)=>{
 state.customer={id:'example'}; state.user={email:'test@example.invalid'};
 state.covers=extra?[{active:true,subscription_id:'s',plan_id:'a'}]:[];
 state.subscriptions=[{id:'s',status:'active'}];
 state.plans=[{id:'a',code:'home_care_core_1999',monthly_price_pence:1999,payment_link_url:'https://payment.invalid/first'},{id:'b',code:'home_care_additional_1799',monthly_price_pence:1799,payment_link_url:'https://payment.invalid/extra'}];
 const start=()=>acceptTermsAndCheckout({id:'house',heating_fuel:fuel});
 await Promise.all(duplicate?[start(),start()]:[start()]);if(duplicate&&window.writes!==1)throw Error('duplicate consent');
};`
const commercialHook=`window.paymentReturn=async uk=>{
 ukActive=uk;verifiedUserId='sample';members=[{org_id:billingReturnOrg,role:'manager'}];$('#org').replaceChildren(new Option('QA',billingReturnOrg));savedEstimateOrg=billingReturnOrg;
 $('#account').hidden=false;$('#membership-editor').hidden=true;
 membershipSaved=true;membershipSelection=uk?ukQuote(20):{v:1,plan:'custom',rows:[[1,0,0,0],[0,0,0,0]],calls:4,grouped:false,service:true,review:false};
 const amount=uk?2900:4166;
 localQR=true;ukPoll=5;
 const status={eligible:false,enabled:true,software_only:uk,monthly_pence:amount,terms_url:ukSite+(uk?'software-terms.html':'terms.html'),terms_version:uk?ukVersion:'pc360-commercial-2026-12-14-v1',currency:'GBP',vat_pence:0,subscription_status:'none',checkout_status:'processing',membership_active:false};
 const actions=[];let fail=false;
 client.functions={invoke:async(name,{body})=>{actions.push(body.action);return fail?{error:new Error('offline')}:{data:{...status}}}};
 const updates={};
 const check=async(name,pattern)=>{
   await refreshBillingStatus();
   updates[name]=pattern.test($('#billing-message').textContent)&&!billingCanStart();
 };
 await check('unconfirmed',billingReturn==='success'?/still being checked/:/No payment is confirmed/);
 Object.assign(status,{subscription_status:'unpaid',checkout_status:'expired'});await check('declined',/needs attention/);
 Object.assign(status,{subscription_status:'active',membership_active:true,subscription_monthly_pence:amount,checkout_status:'complete'});await check('paid',/Membership active/);
 if(uk)updates.confirmation=!$('#uk-confirmation').hidden&&$('#uk-confirmation').textContent.includes('29.00');
 Object.assign(status,{subscription_status:'canceled',membership_active:false});await check('ended',/ended/);
 fail=true;await check('unavailable',/could not be checked/);
 updates.onlyReads=actions.length===5&&actions.every(a=>a==='status');
 return updates;
};

window.checkBilling=(uk,estimate)=>{
 const checks={}; verifiedUserId='user'; members=[{role:'manager',org_id:'org'}]; $('#org').replaceChildren(new Option('QA','org')); savedEstimateOrg='org';
 $('#account').hidden=false;$('#membership-editor').hidden=true;
 membershipSaved=true; ukActive=uk;membershipSelection=uk?ukQuote(20):estimate;
 const amount=uk?2900:16234; const terms=uk?ukVersion:'pc360-commercial-2026-12-14-v1';
 billingState={enabled:true,eligible:true,software_only:uk,monthly_pence:amount,terms_version:terms,terms_url:ukSite+(uk?'software-terms.html':'terms.html')};
 $('#billing-terms-check').checked=false;checks.requiresConsent=!billingCanStart();
 $('#billing-terms-check').checked=true;checks.match=billingCanStart();
 billingState.monthly_pence++;checks.wrongPrice=!billingCanStart();billingState.monthly_pence--;
 billingState.software_only=!uk;checks.wrongProduct=!billingCanStart();billingState.software_only=uk;
 billingBusy=true;checks.busy=!billingCanStart();billingBusy=false;
 billingState.eligible=false;checks.ineligible=!billingCanStart();billingState.eligible=true;
 checks.restore=!!safeBillingRedirect('https://checkout.stripe.com/c/pay/example');
 const id='01c8c07a-5316-4419-960e-111122223333';Object.assign(billingState,{checkout_request_id:id,checkout_status:'open',checkout_monthly_pence:amount,checkout_terms_version:terms,checkout_terms_url:billingState.terms_url,checkout_matches_quote:true});
 checks.resume=billingCanStart();billingState.checkout_matches_quote=false;checks.stale=!billingCanStart();
 Object.assign(billingState,{eligible:false,checkout_status:'none',subscription_status:'past_due',membership_active:false,checkout_request_id:null});
 renderBillingStatus();checks.unpaid=$('#billing-message').textContent.includes('needs attention')&&!billingCanStart();
 Object.assign(billingState,{subscription_status:'none',checkout_status:'processing'});renderBillingStatus();
 checks.pending=$('#billing-message').textContent.includes('processed')&&!billingCanStart();
 Object.assign(billingState,{subscription_status:'canceled',checkout_status:'expired'});renderBillingStatus();
 checks.ended=$('#billing-message').textContent.includes('ended')&&!billingCanStart();
 Object.assign(billingState,{subscription_status:'active',subscription_monthly_pence:amount,checkout_status:'complete',membership_active:true});
 localQR=true;renderBillingStatus();checks.active=$('#billing-message').textContent.includes('confirmed')&&!billingCanStart();
 return checks;
};`
async function setup(browser,width){
 const c=await browser.newContext({viewport:{width,height:width===320?568:844},isMobile:width<900,hasTouch:width<900,serviceWorkers:'block',locale:'en-GB'});
 await c.route('**/*',async r=>{
  const u=new URL(r.request().url());
  if(u.origin==='https://esm.sh')return r.fulfill({body:authStub,contentType:'text/javascript',headers:{'Access-Control-Allow-Origin':'*'}});
  if(u.origin==='https://payment.invalid')return r.fulfill({body:'test destination',contentType:'text/html'});if(!maps[u.origin])return r.abort();
  const file=maps[u.origin]+u.pathname+(u.pathname.endsWith('/')?'index.html':'');
  if(!fs.existsSync(file))return r.fulfill({status:404,body:''});
  if(u.pathname==='/app/'||u.origin===portal){
   let body=fs.readFileSync(file,'utf8');const pos=body.lastIndexOf('</script>');
   body=body.slice(0,pos)+(u.origin===portal?commercialHook:domesticHook)+body.slice(pos);
   return r.fulfill({body,contentType:'text/html'});
  }
  return r.fulfill({path:file});
 });
 c.setDefaultTimeout(4000);
 const p=await c.newPage();p.on('pageerror',e=>{console.log('ERROR',p.url().slice(0,65),e.message);process.exitCode=1});await c.addInitScript(()=>{Object.defineProperty(navigator,'clipboard',{value:{writeText:async()=>{throw Error('manual copy')}}})})
 return p
}
async function fit(p,label){
 const a=await p.evaluate(()=>[innerWidth,document.documentElement.scrollWidth,document.body.innerText.slice(0,32)]);
 if(a[1]>a[0]+1||a[0]!==p.viewportSize().width){console.log('OVERFLOW',p.viewportSize().width,label,a);process.exitCode=1}
}
async function run(browser,w){
 const p=await setup(browser,w);
 p.setDefaultTimeout(20000);
 const tag='?ref=youtube&utm_source=youtube&utm_medium=organic&utm_campaign=profile&utm_content=channel_link';
 await p.goto(home+'/join/'+tag);await fit(p,'chooser');
 const links=await p.locator('nav a').evaluateAll(ls=>ls.map(l=>l.href));assert.equal(links.length,3);assert(links.every(a=>a.includes('channel_link')));
 await p.goto(home+'/'+tag);await fit(p,'home');
 const towns=await p.locator('[aria-label="Local boiler care"] a').evaluateAll(ls=>ls.map(l=>l.href));assert.equal(towns.length,3);
 for (const href of towns){await p.goto(href);await fit(p,'town');assert((await p.locator('.go').getAttribute('href')).includes('channel_link'));if(w===390&&href.includes('st-austell'))await p.screenshot({path:'town.png'})}
 await p.goto(links[0]);await p.locator('#signupName').waitFor();await fit(p,'Domestic');assert(await p.locator('#signUpForm').getByText(/8 characters/).count());
 if(w===390)await p.screenshot({path:'dom.png',fullPage:true});
 if(w===390){
  let requests=0, termsOK=false, pending=null;
  p.on('dialog',async d=>{if(d.type()==='confirm'&&termsOK)await d.accept();else await d.dismiss()});
  await p.evaluate(()=>window.testStart('gas',false,false));assert(!await p.evaluate(()=>window.pending));
  termsOK=true;
  await p.evaluate(()=>window.testStart('electric',false,false));assert(!await p.evaluate(()=>window.pending));
  await p.evaluate(async()=>{window.fail=true;await window.testStart('gas',false,false)});assert.equal(await p.evaluate(()=>pending.monthly_price_pence),1999);
  for(const extra of [false,true]){
   await p.goto(links[0]);await p.locator('#signupName').waitFor();
   const payment=p.waitForRequest(r=>r.url().startsWith('https://payment.invalid/'));
   await p.evaluate(extra=>window.testStart('gas',extra,true),extra).catch(e=>{if(!String(e).includes('destroyed'))throw e});
   const dest=new URL((await payment).url());await p.waitForURL('https://payment.invalid/**',{waitUntil:'load'});console.log('Simulated domestic payment destination',dest.pathname);assert.equal(dest.pathname,extra?'/extra':'/first');assert.equal(dest.searchParams.get('client_reference_id'),'hc_example__house');
  }
  await p.goto(home+'/app/?checkout=complete');await p.getByText('Refresh account',{exact:true}).waitFor({state:'attached'});
 }
 await p.goto(links[1]);assert(await p.isDisabled('#copy-restore'));await fit(p,'Cornwall');await p.locator('#bulk-entry summary').click();await p.fill('#bulk-count','20');await p.fill('#bulk-lpg','1');await p.click('#bulk-add');
 assert((await p.innerText('#monthly')).includes('162.34'));await fit(p,'20 quote');
 await p.click('#copy-restore');await p.waitForSelector('#restore-manual');const link=await p.inputValue('#restore-manual');
 assert.equal(new URL(link).search,'');const estimate=JSON.parse(new URLSearchParams(new URL(link).hash.slice(1)).get('estimate'));assert.equal(estimate.rows.length,20);
 await p.evaluate(()=>{navigator.clipboard.writeText=async s=>{window.linkCopy=s}});await p.click('#copy-restore');assert.equal(await p.evaluate(()=>window.linkCopy),link);
 const other=await setup(browser,w);await other.goto(link);assert((await other.innerText('#monthly')).includes('162.34'));assert(!other.url().includes('#estimate'));await other.goto(cw+'/pricing.html?new=1#estimate=invalid');assert(await other.isDisabled('#copy-restore'));assert((await other.innerText('#estimate-restore-status')).includes('could not'));await other.context().close();
 if(w===390)await p.screenshot({path:'quote.png'});
 await p.click('#continue-estimate');await p.waitForURL(portal+'/**',{waitUntil:'domcontentloaded'});await p.waitForSelector('#login');await fit(p,'Cornwall login');assert((await p.innerText('#incoming-estimate')).includes('162.34'));
 if(w===390){
   const tab=await p.context().newPage();await tab.goto(portal+'/?customer=1');await tab.waitForSelector('#login');assert((await tab.innerText('#incoming-estimate')).includes('162.34')); await tab.close();console.log('New tab estimate retained');
 }
 const checks=await p.evaluate(e=>checkBilling(false,e),estimate);assert(Object.values(checks).every(Boolean),JSON.stringify(checks));
 await p.goto(links[2]);await fit(p,'UK');for(let i=0;i<3;i++)await p.click('#next');await fit(p,'UK demo');await p.fill('#units','20');await p.locator('#units').blur();assert((await p.innerText('body')).includes('£29.00'));await p.click('#continue');await p.waitForURL(portal+'/**',{waitUntil:'domcontentloaded'});await p.waitForSelector('#login');await fit(p,'UK login');assert((await p.innerText('#incoming-estimate')).includes('29.00'));const uk=await p.evaluate(()=>checkBilling(true));assert(Object.values(uk).every(Boolean),JSON.stringify(uk));
 if(w===390){await p.goto(portal+'/?customer=1&software=1&units=101&checkout=1');assert((await p.innerText('#launch-banner')).includes('1 to 100'));}await p.context().close();console.log(w,'OK');
}
async function signupAndReturn(browser){
 const p=await setup(browser,390);p.setDefaultTimeout(15000);
 await p.goto(home+'/app/?signup=1&ref=youtube&utm_source=youtube');
 await p.fill('#signupName','Example User');await p.fill('#signupEmail','customer@example.invalid');await p.fill('#signupPassword','example12345');
 await p.click('#signUpForm button');await p.waitForFunction(()=>window.signup);
 assert.equal(await p.evaluate(()=>window.signup.options.emailRedirectTo),home+'/app/');
 assert((await p.innerText('#authMessage')).includes('confirm'));
 console.log('Domestic simulated registration return OK');
 for(const uk of [false,true]){
  const url=portal+'/?customer=1&signup=1&checkout=1'+(uk?'&software=1&units=20':'');
  await p.goto(url);await p.fill('#signup-form [name=email]','customer@example.invalid');await p.fill('#signup-form [name=password]','example12345');await p.click('#signup-form button');
  await p.waitForFunction(()=>window.signup);
  assert.equal(await p.evaluate(()=>window.signup.options.emailRedirectTo),portal+'/?customer=1'+(uk?'&software=1&units=20':''));
  assert((await p.innerText('#message')).includes('confirmation link'));
  console.log(uk?'UK':'Cornwall','simulated registration return OK');
  for(const event of ['success','cancelled']){
   await p.goto(portal+'/?customer=1&billing='+event+'&billing_org=01c8c07a-5316-4419-960e-111122223333');
   await p.waitForFunction(()=>window.paymentReturn!==undefined);
   const checks=await p.evaluate(u=>window.paymentReturn(u),uk);
   assert(Object.values(checks).every(Boolean),JSON.stringify(checks));
   console.log(uk?'UK':'Cornwall',event,'return pending, decline, paid, cancellation and offline verified');
  }
 }
 await p.context().close();
}

async function liveSmoke(browser){
 const c=await browser.newContext({viewport:{width:390,height:844},isMobile:true,hasTouch:true,serviceWorkers:'block',locale:'en-GB'});
 const p=await c.newPage();p.setDefaultTimeout(18000);
 const get=async path=>{const response=await p.goto(path,{waitUntil:'domcontentloaded'});console.log('Public check',new URL(path).pathname,response.status());assert(response.ok());};
 await get(home+'/');const towns=await p.locator('[aria-label="Local boiler care"] a').evaluateAll(ls=>ls.map(l=>l.href));assert.equal(towns.length,3);
 const map=await c.request.get(home+'/sitemap.xml');assert(map.ok());const xml=await map.text();
 for(const dest of towns){assert(xml.includes('<loc>'+dest+'</loc>'));await get(dest);await fit(p,dest);assert.equal(await p.locator('[rel=canonical]').getAttribute('href'),dest);assert.equal(await p.locator('.go').getAttribute('href'),'/app/?signup=1');assert((await p.innerText('h1')).length>12)}
 await get(home+'/join/');await p.getByText('See prices and join',{exact:true}).waitFor();
 await p.locator('nav .choice').first().click();await p.locator('#signupName').waitFor();await fit(p,'live Domestic');
 assert((await p.innerText('#signUpForm')).includes('8 characters'));assert((await p.innerText('#signUpForm')).includes('239.88'));console.log('Live domestic registration OK');
 await get(cw+'/pricing.html');await p.locator('#bulk-entry summary').click();await p.fill('#bulk-count','20');await p.fill('#bulk-lpg','1');await p.click('#bulk-add');
 assert((await p.innerText('#monthly')).includes('162.34'));await fit(p,'live Cornwall');
 await p.click('#copy-restore');await p.waitForFunction(()=>!!document.querySelector('#restore-result').textContent);
 const manual=await p.inputValue('#restore-manual');
 if(manual){assert.equal(new URL(manual).origin,cw);const other=await browser.newPage({viewport:{width:360,height:800},isMobile:true});await other.goto(manual);assert((await other.innerText('#monthly')).includes('162.34'));await other.close();console.log('Fresh live browser restored estimate')}
 console.log('Live link action:',await p.innerText('#restore-result'));
 await p.click('#continue-estimate');await p.waitForURL(portal+'/**');await p.locator('#signup-form').waitFor();assert((await p.innerText('#incoming-estimate')).includes('162.34'));await fit(p,'live Cornwall signup');
 await get(cw+'/software.html');for(let n=0;n<3;n++)await p.click('#next');await p.fill('#units','20');await p.locator('#units').blur();await p.click('#continue');await p.waitForURL(portal+'/**');await p.locator('#signup-form').waitFor();await fit(p,'live UK signup');assert((await p.innerText('#incoming-estimate')).includes('29.00'));assert((await p.innerText('#portal-title')).includes('UK software'));console.log('Live UK demo, Cornwall and UK registration OK');
 await c.close()
}

(async()=>{const b=await (process.env.ENGINE==="webkit"?webkit:chromium).launch({});try{if(process.env.PUBLIC_CHECK==="yes")return await liveSmoke(b);await Promise.all(process.argv.slice(2).map(w=>run(b,+w)));await signupAndReturn(b)}finally{await b.close()}})().catch(e=>{console.log(e.message.slice(-1100),e.stack.split('\n').filter(x=>x.includes('mobile.cjs')).slice(0,3));process.exitCode=1})
