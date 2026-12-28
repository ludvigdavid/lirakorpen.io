#!/usr/bin/env bash
# Runs on macOS: creates the iOS project (if missing), copies the web app in and sets icon, URL scheme and versions.
set -euo pipefail
cd "$(dirname "$0")"
[ -d ios ] || npx cap add ios
npx cap sync ios
PLIST=ios/App/App/Info.plist
pb() { /usr/libexec/PlistBuddy -c "$1" "$PLIST" 2>/dev/null || true; }
# Sign-in with Google comes back to the app through this URL scheme.
pb "Delete :CFBundleURLTypes"
pb "Add :CFBundleURLTypes array"
pb "Add :CFBundleURLTypes:0 dict"
pb "Add :CFBundleURLTypes:0:CFBundleURLName string se.lirakorpen.app"
pb "Add :CFBundleURLTypes:0:CFBundleURLSchemes array"
pb "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string se.lirakorpen.app"
pb "Delete :CFBundleDisplayName"; pb "Add :CFBundleDisplayName string Lirafotboll"
pb "Delete :ITSAppUsesNonExemptEncryption"; pb "Add :ITSAppUsesNonExemptEncryption bool false"
pb "Delete :UIStatusBarStyle"; pb "Add :UIStatusBarStyle string UIStatusBarStyleLightContent"
pb "Delete :UIViewControllerBasedStatusBarAppearance"; pb "Add :UIViewControllerBasedStatusBarAppearance bool false"
# Why the app asks. The camera and the photo library are only used for pictures the player picks (cover photo, booking proof),
# and for saving an invitation picture. Without these texts iOS closes the app.
say() { pb "Delete :$1"; pb "Add :$1 string $2"; }
say NSCameraUsageDescription "Ta en bild till gruppen eller av din bokningsbekräftelse."
say NSPhotoLibraryUsageDescription "Välj en bild till gruppen eller av din bokningsbekräftelse."
say NSPhotoLibraryAddUsageDescription "Spara inbjudan med QR-kod bland dina bilder."
say NSLocationWhenInUseUsageDescription "Visa matcher, grupper och planer nära dig. Platsen stannar i mobilen."
# Never asked for, but Apple wants the text because the location plugin mentions it (ITMS-90683).
say NSLocationAlwaysAndWhenInUseUsageDescription "Visa matcher, grupper och planer nära dig. Platsen stannar i mobilen."
say NSCalendarsUsageDescription "Lägg till matchen i din kalender."
say CFBundleDevelopmentRegion sv
pb "Delete :CFBundleLocalizations"; pb "Add :CFBundleLocalizations array"
pb "Add :CFBundleLocalizations:0 string sv"; pb "Add :CFBundleLocalizations:1 string en"
pb "Delete :UISupportedInterfaceOrientations"; pb "Add :UISupportedInterfaceOrientations array"
pb "Add :UISupportedInterfaceOrientations:0 string UIInterfaceOrientationPortrait"
pb "Delete :UIRequiresFullScreen"; pb "Add :UIRequiresFullScreen bool true"
# Push: Apple gives the phone's address to the app delegate, which hands it on to the Capacitor plugin.
DELEGATE=ios/App/App/AppDelegate.swift
if ! grep -q capacitorDidRegisterForRemoteNotifications "$DELEGATE"; then
  sed -i '' '$ d' "$DELEGATE" # the last line is the closing brace of the class
  cat >> "$DELEGATE" <<'SWIFT'

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        NotificationCenter.default.post(name: .capacitorDidRegisterForRemoteNotifications, object: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NotificationCenter.default.post(name: .capacitorDidFailToRegisterForRemoteNotifications, object: error)
    }
}
SWIFT
fi
# App icon: one 1024 px image, no transparency.
ICONSET=ios/App/App/Assets.xcassets/AppIcon.appiconset
for f in "$ICONSET"/*.png; do cp resources/icon.png "$f"; done
# Version = the web app's version, build number = the CI run number.
VERSION=$(sed -E 's/.*"version" *: *"([^"]+)".*/\1/' www/version.json)
BUILD=${BUILD_NUMBER:-1}
PBX=ios/App/App.xcodeproj/project.pbxproj
sed -i '' -E "s/MARKETING_VERSION = [^;]+;/MARKETING_VERSION = $VERSION;/g; s/CURRENT_PROJECT_VERSION = [^;]+;/CURRENT_PROJECT_VERSION = $BUILD;/g" "$PBX"
sed -i '' -E "s/IPHONEOS_DEPLOYMENT_TARGET = [^;]+;/IPHONEOS_DEPLOYMENT_TARGET = 16.0;/g; s/TARGETED_DEVICE_FAMILY = [^;]+;/TARGETED_DEVICE_FAMILY = 1;/g" "$PBX"
echo "iOS project ready: $VERSION ($BUILD)"
