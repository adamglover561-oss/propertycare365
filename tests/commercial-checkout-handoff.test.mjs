import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';

const html=readFileSync(new URL('../public/commercial-website/pricing.html',import.meta.url),'utf8');
const start=html.indexOf('function estimatePayload(q)');
const source=html.slice(start,html.indexOf('function estimateText(q)',start));
assert.ok(start>0);

function fixture(estimate){
 let click;const destinations=[];
 const context={URL,URLSearchParams,JSON,latestEstimate:estimate,
  $:id=>{assert.equal(id,'continue-estimate');return {addEventListener(name,callback){assert.equal(name,'click');click=callback;}};},
  location:{assign:url=>destinations.push(url)}};
 vm.runInNewContext(source,context);return {click,destinations};
}

test('calculator checkout keeps every selected appliance quantity across all properties',()=>{
 const estimate={plan:'custom',rows:[{gas:6,lpg:0,oil:0,cylinder:0},{gas:0,lpg:2,oil:1,cylinder:3}],callouts:5,includeService:true,grouped:false,review:false,monthly:12345};
 const f=fixture(estimate);f.click();assert.equal(f.destinations.length,1);
 const url=new URL(f.destinations[0]);assert.equal(url.origin,'https://propertycare360-commercial.onrender.com');assert.equal(url.searchParams.get('customer'),'1');assert.equal(url.searchParams.get('checkout'),'1');
 assert.deepEqual(JSON.parse(new URLSearchParams(url.hash.slice(1)).get('estimate')),{v:1,plan:'custom',rows:[[6,0,0,0],[0,2,1,3]],calls:5,service:true,grouped:false,review:false});
 assert.equal(url.searchParams.has('amount'),false);assert.doesNotMatch(url.hash,/12345/);
});

test('an invalid or unfinished calculator estimate cannot navigate to checkout',()=>{
 const f=fixture(null);f.click();assert.deepEqual(f.destinations,[]);
});

test('the saved handoff contains selections only, even if the page holds unrelated fields',()=>{
 const f=fixture({plan:'essential',rows:[{gas:1,lpg:0,oil:0,cylinder:0,name:'Private address'}],callouts:0,includeService:false,grouped:true,review:false,token:'private'});
 f.click();const value=JSON.parse(new URLSearchParams(new URL(f.destinations[0]).hash.slice(1)).get('estimate'));
 assert.equal(value.grouped,false);assert.doesNotMatch(JSON.stringify(value),/Private address|private|token/);
});
