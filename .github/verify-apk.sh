#!/usr/bin/env bash
# Prints the facts needed for review: package id, versionName, debug flag, signer fingerprint.
set +e

APK=$(ls app/build/outputs/apk/fdroid/debug/*.apk 2>/dev/null | head -n 1)
if [ -z "$APK" ]; then
  echo "NO-APK-FOUND"
  find app/build/outputs -name '*.apk' 2>/dev/null | head -n 5
  exit 0
fi
echo "APK=$APK"
echo "APK-BYTES=$(wc -c < "$APK")"

BT=$(ls -d "${ANDROID_HOME:-/usr/local/lib/android/sdk}"/build-tools/* 2>/dev/null | sort -V | tail -n 1)
echo "BUILD-TOOLS=$BT"

echo "=== BADGING ==="
"$BT/aapt2" dump badging "$APK" 2>/dev/null | grep -E "^(package:|sdkVersion:|targetSdkVersion:|application-label:)" | head -n 6
echo "=== BADGING-END ==="

echo "=== SIGNER ==="
"$BT/apksigner" verify --print-certs "$APK" 2>&1 | grep -E "Signer #1|SHA-256|SHA-1|DN:" | head -n 8
echo "=== SIGNER-END ==="

echo "=== DEBUGGABLE ==="
"$BT/aapt2" dump xmltree --file AndroidManifest.xml "$APK" 2>/dev/null | grep -c "debuggable" | sed 's/^/debuggable-attr-count=/'
echo "=== DEBUGGABLE-END ==="

exit 0
