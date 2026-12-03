#!/usr/bin/env bash
set -euo pipefail

image='system-images;android-37.0;google_apis;x86_64'
sdk_bin="$ANDROID_HOME/cmdline-tools/latest/bin"
if [[ ! -x "$sdk_bin/sdkmanager" ]]; then
    sdkmanager_path="$(find "$ANDROID_HOME/cmdline-tools" -type f -name sdkmanager | sort -V | tail -n 1)"
    [[ -n "$sdkmanager_path" ]]
    sdk_bin="${sdkmanager_path%/*}"
fi
export PATH="$ANDROID_HOME/platform-tools:$PATH"
export ANDROID_AVD_HOME="$RUNNER_TEMP/dialer-avds"
mkdir -p "$ANDROID_AVD_HOME"
avd_dir="$ANDROID_AVD_HOME/dialer-api37.avd"
"$sdk_bin/sdkmanager" --install 'emulator' "$image"
echo no | "$sdk_bin/avdmanager" create avd --force --name dialer-api37 --package "$image" --path "$avd_dir"
test -s "$avd_dir/config.ini"
# The cmdline tools and emulator can otherwise resolve different AVD homes.
printf 'avd.ini.encoding=UTF-8\npath=%s\ntarget=android-37\n' "$avd_dir" \
    > "$ANDROID_AVD_HOME/dialer-api37.ini"
sudo chmod a+rw /dev/kvm

emulator_log="$RUNNER_TEMP/emulator.log"
adb start-server
"$ANDROID_HOME/emulator/emulator" -avd dialer-api37 -no-window -no-audio \
    -no-snapshot -no-boot-anim -gpu swiftshader_indirect > "$emulator_log" 2>&1 &
emulator_pid=$!
trap 'kill "$emulator_pid" 2>/dev/null || true' EXIT
boot_completed=
for attempt in {1..120}; do
    if ! kill -0 "$emulator_pid" 2>/dev/null; then
        break
    fi
    boot_completed="$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" || true
    if [[ "$boot_completed" == 1 ]]; then
        break
    fi
    sleep 2
done
if [[ "$boot_completed" != 1 ]]; then
    cat "$emulator_log"
    exit 1
fi
[[ "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" == 37 ]]

adb root
timeout 60 adb wait-for-device
[[ "$(adb shell id -u | tr -d '\r')" == 0 ]]
unzip -p "$MODULE_ZIP" dialer-package.jar > "$RUNNER_TEMP/dialer-package.jar"
adb push "$RUNNER_TEMP/dialer-package.jar" /data/local/tmp/dialer-package.jar
adb shell chmod 0444 /data/local/tmp/dialer-package.jar
adb shell 'CLASSPATH=/data/local/tmp/dialer-package.jar app_process /system/bin DialerPackage probe' \
    | tee "$RUNNER_TEMP/dialer-probe.log"
grep -Fxq 'probe=ok' "$RUNNER_TEMP/dialer-probe.log"
adb shell 'CLASSPATH=/data/local/tmp/dialer-package.jar app_process /system/bin DialerPackage diagnose'
