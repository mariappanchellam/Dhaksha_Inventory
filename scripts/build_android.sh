#!/usr/bin/env bash
# Builds the Android app (APK) of the QML client. The app connects to the
# server address typed on its sign-in screen.
#   export ANDROID_SDK_ROOT=... ANDROID_NDK_ROOT=... JAVA_HOME=...
#   QT_ANDROID=/path/to/Qt/6.x.y/android_arm64_v8a QT_DESKTOP=/path/to/Qt/6.x.y/gcc_64 scripts/build_android.sh
# To get an installable (signed) APK also set QT_ANDROID_KEYSTORE_PATH,
# QT_ANDROID_KEYSTORE_ALIAS and QT_ANDROID_KEYSTORE_STORE_PASS.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${QT_ANDROID:?Set QT_ANDROID to the Qt Android kit, e.g. ~/Qt/6.11.1/android_arm64_v8a}"
: "${QT_DESKTOP:?Set QT_DESKTOP to the matching desktop Qt kit}"
: "${ANDROID_SDK_ROOT:?Set ANDROID_SDK_ROOT}"
: "${ANDROID_NDK_ROOT:?Set ANDROID_NDK_ROOT}"
SIGN=OFF; [ -n "${QT_ANDROID_KEYSTORE_PATH:-}" ] && SIGN=ON
"$QT_ANDROID/bin/qt-cmake" -S "$ROOT" -B "$ROOT/build/android" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DQT_HOST_PATH="$QT_DESKTOP" -DANDROID_SDK_ROOT="$ANDROID_SDK_ROOT" -DANDROID_NDK_ROOT="$ANDROID_NDK_ROOT" \
    -DQT_ANDROID_SIGN_APK=$SIGN ${EXTRA_CMAKE_ARGS:-}
# Gradle downloads its plug-ins from the internet; retry when the download server is busy.
for attempt in 1 2 3 4 5 6; do
    cmake --build "$ROOT/build/android" && break
    [ "$attempt" = 6 ] && exit 1
    echo "Build attempt $attempt failed, retrying in $((attempt * 60)) s ..."; sleep $((attempt * 60))
done
echo
find "$ROOT/build/android/client/android-build/build/outputs/apk" -name "*.apk"
