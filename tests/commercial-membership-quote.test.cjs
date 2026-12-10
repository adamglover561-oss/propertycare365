// Internal commercial staging regression tests. Run: node --test tests/commercial-membership-quote.test.cjs
// No network, database, customer information or payments.
const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const html=fs.readFileSync(path.join(__dirname,'../public/business-preview/membership-builder/index.html'),'utf8');
const source=html.split('<script>')[1].split('const $=')[0];
const quote=vm.runInNewContext(source+';quote');
const row=(x={})=>({gas:0,lpg:0,oil:0,cylinder:0,...x});
const rows=n=>Array.from({length:n},()=>row());
const valid=[
 ['three-property example',[row({gas:1}),row({oil:1}),row({cylinder:1})],0,5442],
 ['four appliances and four call-outs',[row({gas:2}),row({oil:1}),row({cylinder:1}),row()],4,8650],
 ['25 properties',rows(25),0,2900],
 ['26 properties',rows(26),0,4900],
 ['50 properties',rows(50),0,4900],
 ['51 properties',rows(51),0,7900],
 ['100 properties and 20 calls',rows(100),20,20400],
 ['LPG service',[row({lpg:1})],0,3609]
];
for(const [name,portfolio,calls,expected] of valid)test(name,()=>{const q=quote(portfolio,calls);assert.equal(q.monthly,expected);assert.equal(q.billedAnnual,expected*12);});
test('manual review flagged',()=>assert.equal(quote(rows(1),0,true).review,true));
const invalid=[[rows(101),0],[rows(1),21],[[row({gas:-1})],0],[[row({oil:0.5})],0],[[row({gas:21})],0],[[],0]];
for(const [i,args] of invalid.entries())test('reject invalid input '+i,()=>assert.throws(()=>quote(...args)));
