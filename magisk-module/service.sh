#!/system/bin/sh
# Runs after boot completes on Magisk / KernelSU / APatch
while [ "$(getprop sys.boot_completed)" != "1" ]; do
  sleep 2
done

PKG="com.phonelink.mac"
# Systemlessly mirror the installed APK into priv-app if not already present so
# signature|privileged permissions (CAPTURE_AUDIO_OUTPUT) actually bind on Android 10+.
MODDIR="${0%/*}"
PRIV_DIR="$MODDIR/system/priv-app/PhoneLinkCompanion"
if [ ! -f "$PRIV_DIR/PhoneLinkCompanion.apk" ]; then
  APK_PATH="$(pm path "$PKG" 2>/dev/null | head -n 1 | cut -d: -f2)"
  if [ -n "$APK_PATH" ] && [ -f "$APK_PATH" ]; then
    mkdir -p "$PRIV_DIR"
    cp "$APK_PATH" "$PRIV_DIR/PhoneLinkCompanion.apk"
    chmod 644 "$PRIV_DIR/PhoneLinkCompanion.apk"
  fi
fi

pm grant "$PKG" android.permission.CAPTURE_AUDIO_OUTPUT 2>/dev/null || true
pm grant "$PKG" android.permission.MODIFY_AUDIO_ROUTING 2>/dev/null || true
appops set "$PKG" CAPTURE_AUDIO_OUTPUT allow 2>/dev/null || true
appops set "$PKG" PROJECT_MEDIA allow 2>/dev/null || true
