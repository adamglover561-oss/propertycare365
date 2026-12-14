// Run with Node 22+ and jsdom 26 installed for development. No external calls.
const {test}=require('node:test'), assert=require('node:assert/strict');
const {readFileSync}=require('node:fs'),{join}=require('node:path');
const {JSDOM}=require('jsdom');
const html=readFileSync(join(__dirname,'../public/commercial-website/pricing.html'),'utf8');
function fixture(suffix=''){
 let url='https://commercial.propertycare360.co.uk/pricing.html'+suffix;
 const {window:w}=new JSDOM(html.replace('location.assign(target.href)','window.captured=target.href'),{url,runScripts:'dangerously',beforeParse(w){w.matchMedia=()=>({matches:true})}});
 const $=id=>w.document.getElementById(id);
 const fill=(id,value,type='input')=>{let el=$(id);el.value=value;el.dispatchEvent(new w.Event(type,{bubbles:true}))};
 const click=id=>$(id).click();
 const group=(n,g=0,l=0,o=0,c=0)=>{for(const [i,k] of ['count','gas','lpg','oil','cylinder'].entries())fill('bulk-'+k,[n,g,l,o,c][i]);click('bulk-add')};
 const handover=()=>{w.captured=null;click('continue-estimate');return w.captured&&JSON.parse(new URLSearchParams(new URL(w.captured).hash.slice(1)).get('estimate'))};
 return {w,$,fill,click,group,handover};
}
test('Service with no appliance cannot pass as an inclusive price',()=>{
 const {$,click,handover}=fixture('?plan=professional');
 assert.match($('quick-total').textContent,/39\.99.*before servicing/);assert.equal(handover(),null);click('separate-service');
 assert.equal(handover().service,false);assert.equal(handover().calls,5);
});
test('Software-only estimates remain available',()=>{const {$,handover}=fixture('?plan=essential');assert.equal(handover().service,false);assert.match($('monthly').textContent,/14\.99/);});
test('Single property counts immediately and survives change estimate',()=>{
 const {$,fill,handover}=fixture('?plan=professional');fill('asset-1-gas',6);
 assert.match($('monthly').textContent,/79\.99/);assert.deepEqual(handover().rows,[[6,0,0,0]]);
 let b=fixture('#estimate='+encodeURIComponent(JSON.stringify(handover())));assert.deepEqual(b.handover(),handover());
});
test('Unapplied groups suspend transfer, copy, print, sample and old price',()=>{
 const {$,fill,click,handover}=fixture();fill('asset-1-lpg',1);fill('bulk-gas',6);fill('calls',5,'change');
 for(const k of ['copy-estimate','print-estimate','continue-estimate','sample'])assert.ok($(k).disabled);
 assert.ok($('result').hidden);assert.equal(handover(),null);click('bulk-discard');assert.deepEqual(handover().rows,[[0,1,0,0]]);
});
test('Quick add, one property, five call-outs, six boilers, £79.99',()=>{
 const {$,fill,group,handover}=fixture();fill('calls',5,'change');group(1,6);
 assert.equal($('bulk-gas').value,'0');assert.deepEqual(handover().rows,[[6,0,0,0]]);assert.match($('monthly').textContent,/79\.99/);
});
test('Quick add moves immediately and keeps the submit control in place as the list grows',()=>{
 const {w,$,click,group}=fixture('?plan=custom');
 let focusScroll,adjustment;
 $('bulk-count').scrollIntoView=opts=>{focusScroll=opts};
 w.matchMedia=()=>({matches:false});
 click('show-bulk');
 assert.equal(focusScroll.behavior,'instant');
 const positions=[240,640];
 $('bulk-add').getBoundingClientRect=()=>({top:positions.shift()});
 w.scrollBy=opts=>{adjustment=opts};
 group(3,1);
 assert.equal(adjustment.top,400);assert.equal(adjustment.behavior,'instant');
 assert.match($('bulk-status').textContent,/3 properties added/);
});
test('A double tap adds one group and an immediately re-entered identical group is accepted',()=>{
 const {w,$,group,click,handover}=fixture('?plan=custom');
 let now=1000;
 w.performance.now=()=>now;
 group(3,1);now+=150;click('bulk-add');
 assert.match($('bulk-status').textContent,/3 properties in your estimate/);
 assert.deepEqual(handover().rows,[[1,0,0,0],[1,0,0,0],[1,0,0,0]]);
 group(3,1);assert.equal(handover().rows.length,6);
 now+=1000;click('bulk-add');assert.equal(handover().rows.length,7);
});
test('A returned empty service estimate replaces the unused row',()=>{
 let {group,handover}=fixture('#estimate='+encodeURIComponent(JSON.stringify({v:1,plan:'custom',rows:[[0,0,0,0]],calls:5,service:true,review:false,grouped:false})));group(1,6);assert.deepEqual(handover().rows,[[6,0,0,0]]);
});
test('50 mixed properties in three groups and no leftover quantities',()=>{
 const {$,group,handover}=fixture();group(30,1);group(15,0,0,1);group(5,0,1);
 const p=handover();assert.equal(p.rows.length,50);assert.deepEqual(p.rows[30],[0,0,1,0]);assert.deepEqual(p.rows[49],[0,1,0,0]);
 assert.match($('monthly').textContent,/419\.84/);
});
test('45 LPG, 20 visits, grouped status and specialist override',()=>{
 const {$,group,click,handover}=fixture('?plan=premium');group(45,0,1);assert.match($('monthly').textContent,/445\.00/);
 click('grouped');assert.match($('monthly').textContent,/445\.00/);assert.ok(handover().grouped);assert.ok(handover().review);assert.match($('review-message').textContent,/individual review/);
 click('grouped');assert.equal(handover().review,false);
 click('review');assert.match($('monthly').textContent,/445\.00/);assert.ok(handover().review);
});
test('Capacity, decimals and invalid group cannot silently carry old price',()=>{
 const {$,fill,group,click,handover}=fixture();group(100,1);assert.equal(handover().rows.length,100);
 group(1,1);assert.equal(handover(),null);assert.match($('bulk-status').textContent,/100/);click('bulk-discard');assert.equal(handover().rows.length,100);
 fill('asset-2-gas','2.5');assert.equal(handover(),null);fill('asset-2-gas',1);assert.equal(handover().rows.length,100);
 group(1,21);assert.equal(handover(),null);assert.ok($('bulk-gas').hasAttribute('aria-invalid'));
});
test('Undo restores a blank estimate safely and preserves a nonempty one',()=>{
 const {$,click,fill,handover}=fixture();click('sample');assert.equal(handover().rows.length,3);click('undo-sample');assert.equal(handover(),null);
 fill($('properties').querySelector('input').id,4);click('sample');click('undo-sample');assert.deepEqual(handover().rows,[[4,0,0,0]]);
});

test('published bands match the software-only calculator',()=>{
 const page=fixture('?plan=essential'),win=page.w;
 try {
  for(const [count,pence] of [[1,1499],[5,1499],[6,2499],[15,2499],[16,2900],[25,2900],[26,2980],[50,4900],[51,4960],[100,7900]]){
   const rows=Array.from({length:count},()=>({gas:0,lpg:0,oil:0,cylinder:0}));
   const estimate=win.quote(rows,0,false,false,false);
   assert.equal(estimate.platform,pence);assert.equal(estimate.billedAnnual,pence*12);
  }
 }finally{win.close();}
});
