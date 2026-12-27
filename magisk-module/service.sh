#!/system/bin/sh
# Runs after boot completes on Magisk / KernelSU / APatch
while [ "$(getprop sys.boot_completed)" != "1" ]; do
  sleep 2
done

PKG="com.phonelink.mac"
pm grant "$PKG" android.permission.CAPTURE_AUDIO_OUTPUT 2>/dev/null || true
pm grant "$PKG" android.permission.MODIFY_AUDIO_ROUTING 2>/dev/null || true
appops set "$PKG" CAPTURE_AUDIO_OUTPUT allow 2>/dev/null || true
appops set "$PKG" PROJECT_MEDIA allow 2>/dev/null || true
