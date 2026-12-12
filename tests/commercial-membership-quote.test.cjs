// Internal commercial staging regression tests. Run: node --test tests/commercial-membership-quote.test.cjs
// No network, database, customer information or payments.
const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const html=fs.readFileSync(path.join(__dirname,'../public/business-preview/membership-builder/index.html'),'utf8');
const source=html.split('<script>')[1].split('const $=')[0];
const {quote,applianceQuantity}=vm.runInNewContext(source+';({quote,applianceQuantity})');
const row=(x={})=>({gas:0,lpg:0,oil:0,cylinder:0,...x});
const rows=n=>Array.from({length:n},()=>row());
const valid=[
 ['three-property example',[row({gas:1}),row({oil:1}),row({cylinder:1})],0,5442],
 ['four appliances and four call-outs',[row({gas:2}),row({oil:1}),row({cylinder:1}),row()],4,8650],
 ['25 properties',rows(25),0,2900],
 ['26 properties',rows(26),0,2980],
 ['50 properties',rows(50),0,4900],
 ['51 properties',rows(51),0,4960],
 ['100 properties and 20 calls',rows(100),20,20400],
 ['LPG service',[row({lpg:1})],0,3609]
];
for(const [name,portfolio,calls,expected] of valid)test(name,()=>{const q=quote(portfolio,calls);assert.equal(q.monthly,expected);assert.equal(q.billedAnnual,expected*12);});
test('manual review flagged',()=>assert.equal(quote(rows(1),0,true).review,true));
const invalid=[[rows(101),0],[rows(1),21],[[row({gas:-1})],0],[[row({oil:0.5})],0],[[row({gas:21})],0],[[],0]];
for(const [i,args] of invalid.entries())test('reject invalid input '+i,()=>assert.throws(()=>quote(...args)));

const gas=n=>Array.from({length:n},()=>row({gas:1}));
for(const [n,expected] of [[1,2900],[49,4820],[99,7840],[100,7900]])test('portfolio boundary '+n,()=>assert.equal(quote(rows(n),0).platform,expected));
for(const [n,expected] of [[9,0],[10,4250],[24,10200],[25,21250],[45,38250]])test('grouped discount '+n,()=>assert.equal(quote(gas(n),0,false,true).discount,expected));
test('no discount scattered',()=>assert.equal(quote(gas(45),0).discount,0));
test('review excludes discount',()=>assert.equal(quote(gas(25),0,true,true).discount,0));
test('callouts unchanged',()=>assert.equal(quote(gas(25),4,false,true).calls,30000));
test('mixed asset discount',()=>assert.equal(quote([row({gas:7,oil:2,cylinder:1})],0,false,true).discount,4725));
test('portfolio monotonic',()=>{for(let n=1;n<100;n++)assert.ok(quote(rows(n+1),0).platform>=quote(rows(n),0).platform);});
test('invalid grouped flag',()=>assert.throws(()=>quote(rows(1),0,false,'true')));

const quantityInput=(value,badInput=false)=>({value,validity:{badInput}});
for(const [value,expected] of [['',0],[' ',0],['0',0],['1',1],['20',20],['03',3]])test('mobile quantity '+JSON.stringify(value),()=>assert.equal(applianceQuantity(quantityInput(value)),expected));
for(const [value,badInput] of [['',true],['-1',false],['21',false],['1.5',false],['1e1',false],['abc',false]])test('invalid mobile quantity '+value+'/'+badInput,()=>assert.throws(()=>applianceQuantity(quantityInput(value,badInput))));
test('blank fields and review flag preserve three-property estimate',()=>{const portfolio=[row({gas:applianceQuantity(quantityInput('1')),lpg:applianceQuantity(quantityInput(''))}),row({cylinder:1}),row({oil:1})];assert.equal(quote(portfolio,0).monthly,5442);assert.equal(quote(portfolio,0,true).monthly,5442);assert.equal(quote(portfolio,0,true).review,true);});
