#!/usr/bin/env bash
# Run from mobile/ on a fresh GitHub-hosted Ubuntu runner after assembleDebug.
set -euo pipefail
[[ ${RUNNER_ENVIRONMENT:-} = github-hosted && ${RUNNER_OS:-} = Linux ]]
apk=android/app/build/outputs/apk/debug/app-debug.apk
test -s "$apk"
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"
work=$(mktemp -d "$RUNNER_TEMP/domestic.XXXXXXXX")
pkg=uk.co.propertycare360.app
# An emulator can have private host routes even in airplane mode. Enforce
# network isolation on this test APK and verify the package before it starts.
tools="$(find "$ANDROID_HOME/build-tools" -name aapt -type f | sort -V | tail -1)"
"$tools" dump permissions "$apk" | grep -F 'android.permission.INTERNET'
unzip -p "$apk" assets/public/index.html > "$work/baseline.html"
mkdir -p android/app/src/debug
cat > android/app/src/debug/AndroidManifest.xml <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
          xmlns:tools="http://schemas.android.com/tools">
  <uses-permission android:name="android.permission.INTERNET" tools:node="remove" />
</manifest>
XML
(cd android && ./gradlew --quiet :app:assembleDebug)
"$tools" dump permissions "$apk" > "$work/permissions.txt"
if grep -Fq 'android.permission.INTERNET' "$work/permissions.txt"; then exit 1; fi
unzip -p "$apk" assets/public/index.html | cmp - "$work/baseline.html"
for f in dist/assets/*; do
  unzip -p "$apk" "assets/public/${f#dist/}" | cmp - "$f"
done
echo 'Verified offline debug package without INTERNET and with identical web assets'
export ANDROID_EMULATOR_HOME="$work" ANDROID_USER_HOME="$work" ANDROID_AVD_HOME="$work/avd"
mkdir -p "$ANDROID_AVD_HOME"
cleanup() {
  if [[ -n ${emu:-} ]]; then kill "$emu" 2>/dev/null || true; wait "$emu" || true; fi
  if [[ -n ${kvm_acl:-} ]]; then sudo -n setfacl -x "u:$UID" /dev/kvm || true; fi
  rm -rf -- "$work"
}
trap cleanup EXIT
# Only the ephemeral runner user needs acceleration.
test -c /dev/kvm
if [[ ! -w /dev/kvm || ! -r /dev/kvm ]]; then
  sudo -n setfacl -m "u:$UID:rw" /dev/kvm
  kvm_acl=1
fi
image='system-images;android-35;google_apis;x86_64'
sdkmanager 'platform-tools' 'emulator' "$image" </dev/null
avdmanager create avd -n DomesticTest -p "$ANDROID_AVD_HOME/DomesticTest.avd" -k "$image" -d pixel <<<no
test -s "$ANDROID_AVD_HOME/DomesticTest.avd/config.ini"
if [[ ! -s "$ANDROID_AVD_HOME/DomesticTest.ini" ]]; then
  printf 'avd.ini.encoding=UTF-8\npath=%s/DomesticTest.avd\ntarget=android-35\n' "$ANDROID_AVD_HOME" > "$ANDROID_AVD_HOME/DomesticTest.ini"
fi
config="$ANDROID_AVD_HOME/DomesticTest.avd/config.ini"
sed -i -E '/^(disk.dataPartition.size|hw.sdCard|sdcard.size|sdcard.path)[[:space:]]*=/d' "$config"
printf '\ndisk.dataPartition.size=2048M\nhw.sdCard=no\n' >> "$config"
"$ANDROID_HOME/emulator/emulator" -list-avds | grep -Fx DomesticTest
export ANDROID_SERIAL=emulator-5560
adb start-server
if adb get-state >/dev/null 2>&1; then echo 'Test port already occupied'; exit 1; fi
"$ANDROID_HOME/emulator/emulator" -avd DomesticTest -port 5560 -no-snapshot -no-window \
  -partition-size 2048 -memory 2048 -cores 2 -no-boot-anim -no-audio -no-metrics -gpu swiftshader -http-proxy http://127.0.0.1:1 \
  >"$work/emulator.log" 2>&1 &
emu=$!
for i in {1..150}; do
  kill -0 "$emu" 2>/dev/null || { tail -20 "$work/emulator.log"; exit 1; }
  if [[ $(timeout 4 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') = 1 ]]; then break; fi
  sleep 2
done
[[ $(adb shell getprop sys.boot_completed | tr -d '\r') = 1 ]]
# Cut connectivity before installing the debug app. No user data or sign-in.
adb shell cmd connectivity airplane-mode enable
adb shell svc wifi disable
adb shell svc data disable
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
sleep 3
[[ $(adb shell settings get global airplane_mode_on | tr -d '\r') = 1 ]]
adb install -t "$apk"
adb shell dumpsys package "$pkg" > "$work/package.txt"
grep -Fq "$pkg" "$work/package.txt"
if grep -Fq 'android.permission.INTERNET: granted=true' "$work/package.txt"; then exit 1; fi
adb shell am start -W -n "$pkg/.MainActivity"
pid=$(adb shell pidof -s "$pkg" | tr -d '\r')
[[ $pid =~ ^[0-9]+$ ]]
# Restrict inspection to this app's debug WebView. Never navigate or click.
port=$(adb forward tcp:0 "localabstract:webview_devtools_remote_$pid")
timeout 90 node --input-type=module - "$port" <<'NODE'
import {setTimeout as pause} from 'node:timers/promises';
const host = '127.0.0.1:' + process.argv[2];
function inspect() {
  const links = document.querySelectorAll('#authView .pc-services a');
  const link = links[0], login = document.querySelector('#signInForm');
  if (!login?.getClientRects().length || document.hidden || document.fonts.status !== 'loaded') return 'waiting for sign-in';
  if (window.Capacitor?.getPlatform?.() !== 'android') return 'Android bridge missing';
  if (links.length !== 1 || !link.innerText.includes('Commercial sign-in')) return 'wrong handoff label or count';
  if (link.href !== 'https://propertycare360-commercial.onrender.com/?customer=1') return 'wrong destination';
  const r = link.getBoundingClientRect();
  if (r.height < 44 || r.width < 44) return 'target too small';
  if (r.left < 0 || r.right > innerWidth || r.top < 0 || r.bottom > innerHeight) return 'offscreen';
  if (!link.checkVisibility({checkOpacity:true, checkVisibilityCSS:true}) ||
      !link.contains(document.elementFromPoint(r.x + r.width/2, r.y + r.height/2))) return 'hidden or covered';
  return 'PASS Domestic Android WebView — signed-out Commercial destination visible, ' +
    Math.round(r.width) + ' x ' + Math.round(r.height) + ' CSS px';
}
async function read() {
  const pages = await (await fetch('http://' + host + '/json/list', {signal:AbortSignal.timeout(1500)})).json();
  const page = pages.find(p => p.type === 'page' && /^https:\/\/localhost\/(index\.html)?$/.test(p.url));
  if (!page) return 'waiting for local page';
  const ws = new WebSocket('ws://' + host + new URL(page.webSocketDebuggerUrl).pathname);
  try {
    return await new Promise((resolve, reject) => {
      ws.onopen = () => ws.send(JSON.stringify({id:1, method:'Runtime.evaluate',
        params:{expression:'(' + inspect + ')()', returnByValue:true}}));
      ws.onmessage = e => {
        const m = JSON.parse(e.data);
        if (m.id === 1) resolve(m.result?.result?.value ?? 'WebView evaluation failed');
      };
      ws.onerror = ws.onclose = () => reject(Error('WebView not ready'));
      setTimeout(() => reject(Error('WebView timeout')), 2500).unref();
    });
  } finally { ws.close(); }
}
let result;
for (let i = 0; i < 45; ++i) {
  result = await read().catch(() => 'waiting for debug WebView');
  if (result.startsWith('PASS ')) break;
  await pause(1000);
}
console.log(result);
if (!result.startsWith('PASS ')) process.exitCode = 1;
NODE
