import test from 'node:test';
import assert from 'node:assert/strict';
import { hardenManifest, extractionRules, domains } from './android-release.mjs';
const manifest='<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application android:allowBackup="true" android:label="PC360"><activity/></application><uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/><uses-permission android:name="android.permission.INTERNET"/></manifest>';
test('disable backup and cleartext, remove merged exact alarm privileges without affecting internet',()=>{
 const m=hardenManifest(manifest);
 assert.match(m,/android:allowBackup="false"/);assert.match(m,/android:fullBackupContent="false"/);assert.match(m,/android:dataExtractionRules="@xml\/pc360_data_extraction_rules"/);assert.match(m,/android:usesCleartextTraffic="false"/);
 for(const kind of ['SCHEDULE_EXACT_ALARM','USE_EXACT_ALARM'])assert.equal((m.match(new RegExp('android.permission.'+kind+'" tools:node="remove"','g'))||[]).length,1);
 assert.match(m,/android.permission.INTERNET/);assert.match(m,/android:label="PC360"/);
 assert.throws(()=>hardenManifest('<manifest/>'));
 const again=hardenManifest(m);for(const kind of ['SCHEDULE_EXACT_ALARM','USE_EXACT_ALARM'])assert.equal((again.match(new RegExp('android.permission.'+kind+'" tools:node="remove"','g'))||[]).length,1);
});
test('exclude every supported data domain from both cloud and device transfer',()=>{
 const xml=extractionRules();for(const type of ['cloud-backup','device-transfer']){const section=xml.split('<'+type+'>')[1].split('</'+type+'>')[0];for(const d of domains)assert(section.includes('domain="'+d+'" path="."'));}
});
