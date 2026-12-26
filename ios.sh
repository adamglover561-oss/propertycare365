set -eu
node sim.cjs ios
device=$(xcrun simctl list devices available -j | python3 -c 'import sys,json;devs=json.load(sys.stdin)["devices"];print(next(d["udid"] for rt in sorted(devs,reverse=True) if "iOS" in rt for d in devs[rt] if "iPhone" in d["name"]))')
xcrun simctl list devices | grep "$device"
xcrun simctl boot "$device"
mkdir -p Probe.app
cp domestic.html cornwall.html software.html Probe.app/
xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -parse-as-library -target "$(uname -m)-apple-ios16.0-simulator" Phone.swift -o Probe.app/Probe
cat > Probe.app/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>uk.co.propertycare360.journeyqa</string>
<key>CFBundleName</key><string>Probe</string><key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string><key>UILaunchScreen</key><dict/>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
</dict></plist>
PLIST
xcrun simctl bootstatus "$device" -b
app=uk.co.propertycare360.journeyqa
xcrun simctl install "$device" Probe.app
xcrun simctl launch "$device" "$app"
result="$(xcrun simctl get_app_container "$device" "$app" data)/Documents/result.txt"
for i in {1..60};do if test -f "$result" && grep -q '^software' "$result";then break;fi;sleep 1;done
cat "$result"
test "$(grep -c ' PASS ' "$result")" -eq 3
