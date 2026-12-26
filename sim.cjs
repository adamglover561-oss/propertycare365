// Build local-only test pages from public snapshots. Never connect to a backend.
const fs=require('fs'),read=p=>fs.readFileSync(p,'utf8')
const platform=process.argv[2], code=read('ci.cjs')
const hooks=code.slice(code.indexOf('const authStub='),code.indexOf('async function setup'))
const {commercialHook,domesticHook,authStub}=Function(hooks+';return {commercialHook,domesticHook,authStub}')()
for(const item of ['domestic','cornwall','software']){
 const d=item==='domestic',uk=item==='software'
 const fakeURL=d?'https://propertycare360.co.uk/app/?signup=1':'https://propertycare360-commercial.onrender.com/?customer=1&signup=1&billing=success&billing_org=01c8c07a-5316-4419-960e-111122223333'
 let file=read(d?'domestic/public/app/index.html':'sources/1/public/commercial-production-admin/index.html')
 if(d){
   file=file.replace('<link rel="stylesheet" href="/brand.css?v=20261012">','<style>'+read('release/4/public/brand.css')+'</style>')
    .replace('<script src="/pc360-campaign-v1.js"></script>','').replace('window.location.assign(url);','await openExternal(url);')
    .replace(/import \{ createClient \} from .*?;/,'')
    .replace('function esc(v)','const sync=setupNative({getState:()=>state,reload:async()=>{window.refreshes++},onReminder:()=>{}});function esc(v)')
    .replace(/if\("serviceWorker" in navigator\).*$/m,'');
 }else{
   file=file.replace("const {createClient}=await import('https://esm.sh/@supabase/supabase-js@2.57.4');",'');
 }
 const prefix=`<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:; form-action 'none'">
 <script>window.onerror=(msg,src,line)=>{window.testResult='FAIL '+msg+' line '+line}; window.onunhandledrejection=e=>{window.testResult='FAIL '+e.reason};</script>`
 const native=d?read('domestic/'+platform+'.mjs').replace(/^import .*$/gm,'').replaceAll('export ',''):''
 const setup=`
 const fixtureURL=new URL('${fakeURL}');
 const check=(v,why)=>{if(!v)throw Error(why)};
 const events={},opened=[];window.refreshes=0;
 const Capacitor={getPlatform:()=>'${platform}'},App={addListener:(n,f)=>events[n]=f},Browser={open:async o=>opened.push(o.url)},LocalNotifications={getPending:async()=>({notifications:[]}),addListener(){}};
 const localStorage=window.localStorage,sessionStorage=window.sessionStorage;
 const confirm=()=>true,alert=()=>{};
 ${authStub.replace('export ','')}
 ${native}
 `
 const run=d?`
 ${domesticHook}
 check(document.getElementById('signupName').getBoundingClientRect().width>0,'signup hidden');
 await window.testStart('electric',false,false);check(!opened.length,'non-boiler');
 window.fail=true;await window.testStart('gas',false,false);check(!opened.length,'consent failure');
 window.fail=false;window.writes=0;await window.testStart('gas',false,true);
 check(opened.length===1&&opened[0].startsWith('https://payment.invalid/first?')&&window.writes===1,'first');
 events.appStateChange({isActive:false});events.appStateChange({isActive:true});
 check(window.refreshes===1&&opened.length===1,'resume');
 await window.testStart('oil',true,false);check(opened.length===2&&opened[1].startsWith('https://payment.invalid/extra?'),'additional');
 state.user=null;events.appStateChange({isActive:true});check(window.refreshes===1,'signed out');
 `:`
 ${commercialHook}
 const plan={v:1,plan:'custom',rows:Array.from({length:20},()=>[0,1,0,0]),calls:0,grouped:false,service:true,review:false};
 for(const [k,v] of Object.entries(checkBilling(${uk},plan)))check(v,k);
 for(const [k,v] of Object.entries(await paymentReturn(${uk})))check(v,k);
 `
 let target=file.indexOf('<script type="module">'),end=file.indexOf('</script>',target);
 if(target<0||end<0)throw Error('missing module')
 const main=file.slice(target+'<script type="module">'.length,end).replace(/(?<![\w.])location\.(search|origin|hash|href|pathname)/g,'fixtureURL.$1')
 const combined=setup+'\n'+main+'\n'+run+'\nwindow.testResult="PASS '+item+' "+innerWidth+"px";'
 new Function('return (async()=>{'+combined+'})()')
 file=(file.slice(0,target)+'<script>(async()=>{'+combined+'})().catch(err=>window.testResult="FAIL '+item+' "+err.message);</script>'+file.slice(end+9)).replace('<head>','<head>'+prefix)
 fs.writeFileSync(item+'.html',file)
}
