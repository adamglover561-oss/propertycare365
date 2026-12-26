set -eu
node sim.cjs android
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -name '35.*'|sort -V|tail -1)
api="$ANDROID_HOME/platforms/android-35/android.jar"
sys='system-images;android-34;google_apis;x86_64'
sdkmanager "$sys" 'platforms;android-35' 'build-tools;35.0.0' 'emulator' > sdk.log
tools="$ANDROID_HOME/build-tools/35.0.0"
export ANDROID_USER_HOME="$HOME/.android"
export ANDROID_AVD_HOME="$HOME/.android/avd"
mkdir -p "$ANDROID_AVD_HOME"
echo no | avdmanager create avd -n qa --package "$sys" -d pixel_6
avdmanager list avd
if ! test -s "$ANDROID_AVD_HOME/qa.ini"; then
  avd="$(find "$HOME" "$ANDROID_HOME" -name qa.ini -type f -print -quit)"
  test -n "$avd"
  export ANDROID_AVD_HOME="$(dirname "$avd")"
fi
cat "$ANDROID_AVD_HOME/qa.ini"
emulator -list-avds
emulator -avd qa -no-window -no-snapshot -no-audio -no-boot-anim -gpu swiftshader -memory 2600 > boot.log 2>&1 &
pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT
mkdir -p assets classes
cp domestic.html cornwall.html software.html assets/
cat > AndroidManifest.xml <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="uk.co.propertycare360.journeyqa">
<uses-sdk android:minSdkVersion="26" android:targetSdkVersion="34"/>
<application android:theme="@android:style/Theme.Material.Light.NoActionBar"><activity android:name=".Probe" android:exported="true"/></application></manifest>
XML
javac -source 8 -target 8 -classpath "$api" -d classes Probe.java
"$tools/d8" --min-api 26 --lib "$api" --output . classes/uk/co/propertycare360/journeyqa/*.class
"$tools/aapt2" link -I "$api" --manifest AndroidManifest.xml -A assets -o probe.apk
zip -q probe.apk classes.dex
"$tools/zipalign" -f 4 probe.apk aligned.apk
keytool -genkeypair -keystore debug.jks -alias debug -storepass android -keypass android -keyalg RSA -validity 1 -dname 'CN=Ephemeral Emulator Test'
"$tools/apksigner" sign --ks debug.jks --ks-pass pass:android aligned.apk
for i in {1..130}; do if ! kill -0 "$pid";then tail -16 boot.log;exit 1;fi;if adb shell getprop sys.boot_completed 2>/dev/null|grep -q 1;then break;fi;sleep 2;done
adb install aligned.apk
adb shell am start -n uk.co.propertycare360.journeyqa/.Probe
for i in {1..70};do adb logcat -d -s ProbeQA:I > status;grep -q DONE status && break;sleep 1;done
cat status
test "$(grep -c PASS status)" -eq 3
