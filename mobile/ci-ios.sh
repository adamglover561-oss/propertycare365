#!/bin/bash
# Run only after an unmodified Release build has compiled for the simulator.
set -euo pipefail
test "$RUNNER_ENVIRONMENT" = github-hosted
bundle=uk.co.propertycare360.app
release=build/ios/Build/Products/Release-iphonesimulator/App.app
test "$(plutil -extract CFBundleIdentifier raw "$release/Info.plist")" = "$bundle"
cmp dist/index.html "$release/public/index.html"
work="$(mktemp -d "$RUNNER_TEMP/phone.XXXXXXXX")"
cp -R ios "$work/ios"
# Capacitor's Swift package uses relative paths to the mobile dependency directory.
ln -s "$PWD/node_modules" "$work/node_modules"
scene="$work/ios/App/App/SceneDelegate.swift"
grep -Fq 'window?.makeKeyAndVisible()' "$scene"
sed -i '' '/window?.makeKeyAndVisible()/a\
        self.checkAccountLink()
' "$scene"
cat >> "$scene" <<'SWIFT'

#if DEBUG && targetEnvironment(simulator)
import WebKit
extension SceneDelegate {
    func checkAccountLink(_ remaining: Int = 100) {
        let result = FileManager.default.temporaryDirectory.appendingPathComponent("link-check.txt")
        guard remaining > 0 else {
            try? "TIMEOUT".write(to: result, atomically: true, encoding: .utf8)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self else { return }
            guard let host = self.window?.rootViewController as? CAPBridgeViewController,
                  let web = host.webView, !web.isLoading else {
                self.checkAccountLink(remaining - 1)
                return
            }
            let probe = """
            (() => {
              if (!window.Capacitor?.isNativePlatform() || window.Capacitor.getPlatform() !== 'ios' ||
                  document.readyState !== 'complete') return 'WAIT';
              const nav = '#authView .pc-services a';
              const a = document.querySelector(nav);
              if (!a || document.querySelectorAll(nav).length !== 1) return 'LINK_COUNT';
              if (!window.Capacitor.isPluginAvailable('Browser')) return 'NO_BROWSER';
              if (a.href !== 'https://propertycare360-commercial.onrender.com/?customer=1') return 'BAD_TARGET';
              if (!a.textContent.includes('Commercial sign-in')) return 'LABEL';
              function visible() {
                const r = a.getBoundingClientRect();
                return r.width >= 44 && r.height >= 44 && r.left >= 0 && r.right <= innerWidth + 1 &&
                  a.contains(document.elementFromPoint(r.left+r.width/2, r.top+r.height/2));
              }
              if (!visible()) return 'LOGIN_LINK_COVERED';
              document.getElementById('signUpTab').click();
              if (!document.getElementById('signUpForm').offsetHeight) return 'WAIT';
              if (!visible()) return 'SIGNUP_LINK_COVERED';
              document.getElementById('signInTab').click();
              return document.getElementById('signInForm').offsetHeight && visible() ? 'PASS' : 'RETURN';
            })()
            """
            web.evaluateJavaScript(probe) { value, error in
                let status = value as? String ?? "CHECK_FAILED"
                if status == "WAIT" { self.checkAccountLink(remaining - 1); return }
                try? status.write(to: result, atomically: true, encoding: .utf8)
            }
        }
    }
}
#endif
SWIFT
xcrun simctl list devices available -j > "$work/phones.json"
read -r device runtime < <(node - "$work/phones.json" <<'JS'
const {devices} = require(process.argv[2]);
const latest = Object.keys(devices).filter(k=>k.includes('.iOS-')).sort((a,b)=>b.localeCompare(a,'en',{numeric:true}));
for (const id of latest) {
  const phone = devices[id].find(x => x.isAvailable && x.name.startsWith('iPhone') && x.deviceTypeIdentifier);
  if (phone) { console.log(phone.deviceTypeIdentifier,id); process.exit(0); }
}
process.exit(1);
JS
)
echo "Checking $device on $runtime"
phone="$(xcrun simctl create DomesticLinkCheck "$device" "$runtime")"
trap 'xcrun simctl shutdown "$phone" || true; xcrun simctl delete "$phone" || true' EXIT
xcrun simctl boot "$phone"
xcodebuild -project "$work/ios/App/App.xcodeproj" -scheme App -configuration Debug \
  -destination "platform=iOS Simulator,id=$phone" -derivedDataPath "$work/build" \
  CODE_SIGNING_ALLOWED=NO -quiet build
debug="$work/build/Build/Products/Debug-iphonesimulator/App.app"
cmp "$release/public/index.html" "$debug/public/index.html"
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" "$debug"
xcrun simctl launch "$phone" "$bundle"
result="$(xcrun simctl get_app_container "$phone" "$bundle" data)/tmp/link-check.txt"
for i in {1..75}; do
  if [[ -s "$result" ]]; then
    echo "Domestic iPhone sign-in, signup, Commercial URL, Browser plugin and hit testing: $(cat "$result")"
    test "$(cat "$result")" = PASS
    exit 0
  fi
  sleep 1
done
echo 'The iPhone simulator did not finish the check.'
exit 1
