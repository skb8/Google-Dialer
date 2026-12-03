#!/system/bin/sh

MODDIR=${0%/*}
umask 077
exec > "$MODDIR/diagnostics.log" 2>&1

support=com.google.android.dialer.support
allowlist=privapp-permissions-google-dialer-module.xml
state="$MODDIR/layout.state"
if [ ! -r "$state" ]; then
    printf '%s\n' 'error=module layout state is missing'
    exit 1
fi

printf 'android_api=%s\n' "$(getprop ro.build.version.sdk)"
printf 'oplus_rom=%s\n' "$(getprop ro.build.version.oplusrom)"
printf 'oppo_rom=%s\n' "$(getprop ro.build.version.opporom)"
printf 'realme_rom=%s\n' "$(getprop ro.build.version.realmeui)"
cat "$state"
remaining=60
while [ "$(getprop sys.boot_completed)" != 1 ]; do
    if [ "$remaining" -eq 0 ]; then
        printf '%s\n' 'error=boot did not complete within 120 seconds'
        exit 1
    fi
    sleep 2
    remaining=$((remaining - 1))
done

partition="$(sed -n 's/^partition=//p' "$state")"
case "$partition" in
    /product)
        staged="$MODDIR/system/product"
        [ ! -d "$MODDIR/product" ] || staged="$MODDIR/product"
        ;;
    /system) staged="$MODDIR/system" ;;
    *) printf '%s\n' 'error=invalid module partition'; exit 1 ;;
esac

check_overlay() {
    relative=$1
    live="$partition/$relative"
    if [ ! -r "$live" ]; then
        printf 'overlay_missing=%s\n' "$live"
    elif [ ! -r "$staged/$relative" ]; then
        printf 'path_readable_overlay_unverified=%s\n' "$live"
    elif cmp -s "$staged/$relative" "$live"; then
        printf 'mounted=%s\n' "$live"
        /system/bin/ls -ZdL "$live"
    else
        printf 'overlay_different=%s\n' "$live"
    fi
}

if grep -Fxq 'app=overlay' "$state"; then
    check_overlay priv-app/GoogleDialer/GoogleDialer.apk
    check_overlay "etc/permissions/$allowlist"
fi
if grep -Fxq 'library=overlay' "$state"; then
    check_overlay "framework/$support.jar"
    check_overlay "etc/permissions/$support.xml"
fi
if grep -Fxq 'feature_xml=overlay' "$state"; then
    check_overlay etc/permissions/google-dialer-module-feature.xml
fi

if pm list libraries | tr -d '\r' | grep -Fxq "library:$support"; then
    printf '%s\n' 'support_library_registered=true'
    jar="$(dumpsys package libraries | awk -v library="$support" '$1 == library && $NF ~ /^\// { print $NF; exit }')"
    if [ -n "$jar" ]; then
        printf 'registered_jar=%s\n' "$jar"
        if [ -r "$jar" ]; then
            printf '%s\n' 'registered_jar_readable=true'
        else
            printf '%s\n' 'registered_jar_readable=false'
        fi
    fi
else
    printf '%s\n' 'support_library_registered=false'
fi
if pm list features | tr -d '\r' | grep -Fxq 'feature:com.google.android.apps.dialer.SUPPORTED'; then
    printf '%s\n' 'dialer_supported_feature=true'
else
    printf '%s\n' 'dialer_supported_feature=false'
fi

car_service="$(getprop ro.android.car.carservice.package)"
if app_info="$(CLASSPATH="$MODDIR/dialer-package.jar" /system/bin/app_process /system/bin DialerPackage diagnose "$car_service")"; then
    printf '%s\n' "$app_info"
    if grep -Fxq 'app=overlay' "$state" &&
        ! printf '%s\n' "$app_info" | grep -Fxq 'privileged=true'; then
        printf '%s\n' 'error=Android did not load Google Phone as a privileged app'
    fi
else
    printf '%s\n' 'error=Android package diagnostics failed'
fi
