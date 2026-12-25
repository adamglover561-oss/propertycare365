import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import xml2js from 'xml2js';

const tools = 'http://schemas.android.com/tools';
const domains = ['root', 'file', 'database', 'sharedpref', 'external',
  'device_root', 'device_file', 'device_database', 'device_sharedpref'];
const denyBackup = { exclude: domains.map(domain => ({ $: { domain, path: '.' } })) };
const alarms = ['android.permission.SCHEDULE_EXACT_ALARM', 'android.permission.USE_EXACT_ALARM'];
const xml = new xml2js.Builder({ headless: true });

// Capacitor regenerates this project for every build. Apply policy before Gradle merges
// the notification plugin's manifest, without changing the installed dependency.
export async function configureAndroid(main) {
  const file = join(main, 'AndroidManifest.xml');
  const { manifest } = await xml2js.parseStringPromise(await readFile(file, 'utf8'));
  if (manifest?.application?.length !== 1 || !manifest.$?.['xmlns:android']) {
    throw new Error('Unexpected Android application manifest');
  }
  if (manifest.$['xmlns:tools'] && manifest.$['xmlns:tools'] !== tools) {
    throw new Error('Unexpected Android tools namespace');
  }
  manifest.$['xmlns:tools'] = tools;
  const app = manifest.application[0];
  app.$ = { ...app.$, 'android:allowBackup': 'false', 'android:fullBackupContent': 'false',
    'android:dataExtractionRules': '@xml/pc360_data_extraction_rules' };
  const original = manifest['uses-permission'] ?? [];
  manifest['uses-permission'] = [
    ...original.filter(p => !alarms.includes(p.$['android:name'])),
    ...alarms.map(name => ({ $: { 'android:name': name, 'tools:node': 'remove' } }))
  ];

  const dir = join(main, 'res', 'xml');
  await mkdir(dir, {recursive: true});
  await writeFile(join(dir, 'pc360_data_extraction_rules.xml'), xml.buildObject({
    'data-extraction-rules': { 'cloud-backup': denyBackup, 'device-transfer': denyBackup }
  }) + '\n');
  await writeFile(file, xml.buildObject({ manifest }) + '\n');
}
