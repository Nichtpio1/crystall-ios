#!/usr/bin/env bash
# Which keyboard opens in Crystall? keyboard_test.sh <results>. Three small apps in Apple's simulator: a plain one ("another
# app"), one with the keyboard code as it was and one with the code as it is now
set -u
cd "$(dirname "$0")/.."
R=$1; W=$(mktemp -d); T=scripts/keyboard_test
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path); ARCH=$(uname -m)
for kind in other before now; do
  A="$W/$kind.app"; mkdir -p "$A/en.lproj" "$A/de.lproj"; echo '"a" = "a";' | tee "$A/en.lproj/Localizable.strings" > "$A/de.lproj/Localizable.strings"
  extra=; [ $kind = before ] && extra=$T/before.m; [ $kind = now ] && extra=Natives/CrystallKeyboardLanguage.m
  clang -target $ARCH-apple-ios16.0-simulator -isysroot "$SDK" -fobjc-arc -w -framework UIKit -framework Foundation $T/main.m $extra -o "$A/$kind" || exit 1
  cat > "$A/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>test.$kind</string><key>CFBundleExecutable</key><string>$kind</string>
<key>CFBundleName</key><string>$kind</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>en</string><key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array><key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/><key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key>
<array><dict><key>UISceneConfigurationName</key><string>d</string><key>UISceneDelegateClassName</key><string>Scene</string></dict></array></dict></dict></dict></plist>
P
  codesign -f -s - "$A" 2>/dev/null
done
RUNTIME=$(xcrun simctl list runtimes iOS | grep -v unavailable | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS[^ ]*' | tail -1)
for type in "iPad Air 11-inch (M3)" "iPad Air 11-inch (M2)" "iPad Air (5th generation)"; do
  U=$(xcrun simctl create kb "$type" "$RUNTIME" 2>/dev/null) && break
done
echo "$type, $RUNTIME, $ARCH"
DE='de_DE@sw=QWERTZ-German;hw=Automatic'; EN='en_US@sw=QWERTY;hw=Automatic'
run() { # <name of the picture> <kind> <more arguments>; PRESS=en presses the globe
  local shot=$1 kind=$2; shift 2
  local D="$W/$shot"; mkdir -p "$D"; echo "$shot"
  SIMCTL_CHILD_OUT="$D" SIMCTL_CHILD_PRESS="${PRESS:-}" xcrun simctl launch "$U" test.$kind "$@" > /dev/null || echo "  did not start"
  for i in $(seq 60); do
    [ -f "$D/picture" ] && { xcrun simctl io "$U" screenshot --type=jpeg "$D/p.jpg" > /dev/null 2>&1; sips -Z 800 "$D/p.jpg" --out "$R/$shot.jpg" > /dev/null; rm "$D/picture"; [ -n "${PRESS:-}" ] || break; }
    [ -f "$D/done" ] && break; sleep 0.5
  done
  cat "$D/log"; xcrun simctl terminate "$U" test.$kind 2>/dev/null
}
ipad() { # <language of the iPad> <keyboards in the order of its settings>
  xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" -b > /dev/null
  xcrun simctl spawn "$U" defaults write -g AppleLanguages -array "$1"; shift
  xcrun simctl spawn "$U" defaults write -g AppleKeyboards -array "$@"
  xcrun simctl spawn "$U" defaults delete com.apple.keyboard.preferences KeyboardLastUsed 2>/dev/null
  xcrun simctl spawn "$U" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
  xcrun simctl shutdown "$U"; xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b > /dev/null
  for kind in other before now; do xcrun simctl uninstall "$U" test.$kind 2>/dev/null; xcrun simctl install "$U" "$W/$kind.app"; done
}
export SIMCTL_CHILD_NAMES=1
echo "===== German iPad, Crystall in English"
ipad de-DE "$DE" "$EN"
run german-other other; unset SIMCTL_CHILD_NAMES
run german-before before -AppleLanguages "(en)"
run german-now now -AppleLanguages "(en)"
PRESS=en run german-now-globe now -AppleLanguages "(en)"
echo "===== English iPad, German is what was used last in another app"
ipad en-US "$EN" "$DE"
PRESS=de run english-other-globe other
SIMCTL_CHILD_NAMES=1 run english-other other
run english-before before
run english-now now
run english-now-en now -AppleLanguages "(en)"
xcrun simctl spawn "$U" defaults read com.apple.keyboard.preferences | head -30
xcrun simctl delete "$U" 2>/dev/null
exit 0
