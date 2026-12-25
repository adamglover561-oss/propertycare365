import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import xml2js from 'xml2js';
import {configureAndroid} from './android-privacy.mjs';

async function fixture(t, source) {
  const dir = await mkdtemp(join(tmpdir(), 'pc360-manifest-'));
  t.after(() => rm(dir, {recursive:true,force:true}));
  await writeFile(join(dir, 'AndroidManifest.xml'), source);
  return dir;
}
test('backup exclusions and permission removals survive repeated preparation', async t => {
  const dir = await fixture(t, `<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:allowBackup="true"><activity android:name=".MainActivity"/></application>
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>
  </manifest>`);
  await configureAndroid(dir);
  const read = () => readFile(join(dir, 'AndroidManifest.xml'), 'utf8');
  const first = await read();
  await configureAndroid(dir);
  assert.equal(await read(),first);
  const {manifest:m} = await xml2js.parseStringPromise(first);
  const app = m.application[0];
  assert.equal(app.activity[0].$['android:name'],'.MainActivity');
  assert.equal(app.$['android:allowBackup'],'false');
  assert.equal(app.$['android:fullBackupContent'],'false');
  assert.equal(app.$['android:dataExtractionRules'],'@xml/pc360_data_extraction_rules');
  assert.deepEqual(m['uses-permission'].map(p=>[p.$['android:name'],p.$['tools:node']]),[
    ['android.permission.INTERNET',undefined],
    ['android.permission.SCHEDULE_EXACT_ALARM','remove'],
    ['android.permission.USE_EXACT_ALARM','remove']
  ]);
  const rules = await xml2js.parseStringPromise(await readFile(join(dir,'res/xml/pc360_data_extraction_rules.xml'),'utf8'));
  for (const target of ['cloud-backup','device-transfer']) {
    const excludes = rules['data-extraction-rules'][target][0].exclude;
    assert.ok(excludes.every(e=>e.$.path==='.'));
    assert.deepEqual(excludes.map(e=>e.$.domain).sort(),
      ['root','file','database','sharedpref','external','device_root','device_file','device_database','device_sharedpref'].sort());
  }
});
test('rejects a missing application without silently rewriting the project',async t=>{
  const dir=await fixture(t,'<manifest/>');
  await assert.rejects(configureAndroid(dir),/Unexpected Android application/);
});
