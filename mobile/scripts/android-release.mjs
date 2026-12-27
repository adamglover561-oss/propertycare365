import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

export const domains=['root','file','database','sharedpref','external','device_root','device_file','device_database','device_sharedpref'];
export function hardenManifest(input){
 const app=/<application\b[^>]*>/g;
 if([...input.matchAll(app)].length!==1)throw Error('Unexpected Android application manifest');
 let output=input.replace(app,tag=>tag.replace(/\s+android:(?:allowBackup|fullBackupContent|dataExtractionRules|usesCleartextTraffic)="[^"]*"/g,'').replace(/>$/,' android:allowBackup="false" android:fullBackupContent="false" android:dataExtractionRules="@xml/pc360_data_extraction_rules" android:usesCleartextTraffic="false">'));
 if(!/xmlns:tools=/.test(output))output=output.replace(/<manifest\b/,'<manifest xmlns:tools="http://schemas.android.com/tools"');
 const exact=['SCHEDULE_EXACT_ALARM','USE_EXACT_ALARM'];
 for(const permission of exact){
  const pattern=new RegExp('<uses-permission\\b[^>]*android:name="android\\.permission\\.'+permission+'"[^>]*/>','g');
  output=output.replace(pattern,'');
 }
 // The plugin's merged manifest may declare the exact-alarm special permission.
 // Appointment reminders can be inexact. Never request exact-alarm privileges.
 return output.replace(/\s*<\/manifest>/,'\n'+exact.map(p=>'    <uses-permission android:name="android.permission.'+p+'" tools:node="remove" />').join('\n')+'\n</manifest>');
}
export function extractionRules(){
 const rules=domains.map(domain=>'    <exclude domain="'+domain+'" path="." />').join('\n');
 return '<?xml version="1.0" encoding="utf-8"?>\n<data-extraction-rules>\n  <cloud-backup>\n'+rules+'\n  </cloud-backup>\n  <device-transfer>\n'+rules+'\n  </device-transfer>\n</data-extraction-rules>\n';
}
export async function hardenAndroid(app){
 const manifest=join(app,'src/main/AndroidManifest.xml');
 await writeFile(manifest,hardenManifest(await readFile(manifest,'utf8')));
 const xmlDir=join(app,'src/main/res/xml');
 await mkdir(xmlDir,{recursive:true});
 await writeFile(join(xmlDir,'pc360_data_extraction_rules.xml'),extractionRules());
 const gradle=join(app,'build.gradle');
 const build=await readFile(gradle,'utf8');
 if(!/\bversionCode\s+[123]\b/.test(build)||!/\bversionName\s+["']1\.0(?:\.1)?["']/.test(build))throw Error('Unexpected Android version; review before packaging');
 await writeFile(gradle,build.replace(/\bversionCode\s+[12]\b/,'versionCode 3').replace(/\bversionName\s+["']1\.0["']/,'versionName "1.0.1"'));
}
