// Commercial staging regression tests. Run: node --test tests/commercial-onboarding.test.cjs
// Uses fictional data only; no network, auth, database or payments.
const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const html=fs.readFileSync(path.join(__dirname,'../public/business-preview/release-candidate/index.html'),'utf8');
const extract=n=>{
 const m=html.match(new RegExp('(?:async )?function '+n+'\\([^\\n]*?\\)\\{(?:[^\\n]*\\}|[\\s\\S]*?\\n\\})'));
 assert.ok(m,'Missing source function '+n);return m[0];
};
const source=html.match(/const spreadsheetFields=[^\n]+/)[0]+'\n'+['propertyKey','parsePropertyBatch','parseSpreadsheetCsv','normalizeHeading','matchSpreadsheetHeaders','mapSpreadsheetRows','mergeImportedAssets','validateCertificatePdf','certificatePath'].map(extract).join('\n');
const f=vm.runInNewContext(source+';({parsePropertyBatch,parseSpreadsheetCsv,matchSpreadsheetHeaders,mapSpreadsheetRows,mergeImportedAssets,validateCertificatePdf,certificatePath})');
const header='Property Address,Postcode,Property Type,Fuel Type,Gas Boilers,LPG Boilers,Oil Boilers,Unvented Cylinders';
const csv=header+'\n'+Array.from({length:50},(_,i)=>'"Unit '+(i+1)+', Test Site",PL25 1AA,Holiday Let,'+(i%2?'Oil':'Natural Gas')+','+(i%2?0:1)+',0,'+(i%2?1:0)+',0').join('\n');
const matrix=f.parseSpreadsheetCsv(csv),mapping=f.matchSpreadsheetHeaders(matrix[0]);
const batch=f.parsePropertyBatch(f.mapSpreadsheetRows(matrix,mapping),[]);
const inserted=batch.map((p,i)=>({...p,id:String(i)}));
const merged=f.mergeImportedAssets({old:{gas:1}},batch,inserted,inserted);
test('50 fictional properties import',()=>assert.equal(batch.length,50));
test('all 8 spreadsheet columns matched',()=>assert.equal(mapping.join(','),'0,1,2,3,4,5,6,7'));
test('25 gas and 25 oil appliance quantities carried forward',()=>{assert.equal(Object.values(merged).reduce((a,x)=>a+x.gas,0),25);assert.equal(Object.values(merged).reduce((a,x)=>a+x.oil,0),25);});
test('stale imported property IDs removed',()=>assert.ok(!('old' in merged)));
test('duplicate normalized postcode and name rejected',()=>assert.throws(()=>f.parsePropertyBatch('A\tPL25 1AA\trental\tgas\n a \tPL251AA\trental\tgas',[])));
test('existing property duplicate rejected',()=>assert.throws(()=>f.parsePropertyBatch('Unit 1, Test Site\tPL25 1AA\trental\tgas',batch)));
test('101-property batch rejected',()=>assert.throws(()=>f.parsePropertyBatch(Array.from({length:101},(_,i)=>'P'+i+'\t\trental\tgas').join('\n'),[])));
test('negative appliance quantity rejected',()=>assert.throws(()=>f.parsePropertyBatch('A\t\trental\tgas\t-1\t0\t0\t0',[])));
test('malformed CSV rejected',()=>assert.throws(()=>f.parseSpreadsheetCsv('"unclosed')));
const fake=(name,size,bytes)=>({name,size,slice:()=>({arrayBuffer:async()=>new Uint8Array(bytes).buffer})});
test('PDF signature accepted by client validator',async()=>{await f.validateCertificatePdf(fake('test.pdf',10,[37,80,68,70,45]));});
test('renamed non-PDF rejected',()=>assert.rejects(()=>f.validateCertificatePdf(fake('test.pdf',10,[1,2,3,4,5]))));
test('over-10MB PDF rejected',()=>assert.rejects(()=>f.validateCertificatePdf(fake('test.pdf',10485761,[37,80,68,70,45]))));
test('certificate path scoped to organisation',()=>assert.equal(f.certificatePath('a','b'),'a/b.pdf'));
// These checks do not prove server-side storage isolation or real upload/download.
