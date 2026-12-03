#!/system/bin/sh

[ "$BOOTMODE" = true ] || abort "! Install this module from the Magisk app."
sdk="$(getprop ro.build.version.sdk)"
case "$sdk" in
    ''|*[!0-9]*) abort "! Could not determine the Android version." ;;
esac
[ "$sdk" -ge 28 ] || abort "! Android 9 or newer is required."

for pixelify in /data/adb/modules/Pixelify /data/adb/modules/PixelifyNext; do
    if [ -d "$pixelify" ] && [ ! -e "$pixelify/disable" ] && [ ! -e "$pixelify/remove" ]; then
        abort "! Disable Pixelify, reboot, then install Google Dialer."
    fi
done

support=com.google.android.dialer.support
mount_point=/product
partition="$MODPATH/system/product"
if [ ! -d /product/etc/permissions ]; then
    mount_point=/system
    partition="$MODPATH/system"
    mkdir -p "$partition/etc/permissions" "$partition/framework" ||
        abort "! Could not create the system overlay."
    mv "$MODPATH/system/product/framework/$support.jar" "$partition/framework/" ||
        abort "! Could not move the Dialer support library."
    sed 's@/product/framework/@/system/framework/@' \
        "$MODPATH/system/product/etc/permissions/$support.xml" > "$partition/etc/permissions/$support.xml" ||
        abort "! Could not update the Dialer library path."
    rm -rf "$MODPATH/system/product"
fi

package=com.google.android.dialer
app="$partition/priv-app/GoogleDialer"
previous=/data/adb/modules/google_dialer
if pm list packages -s --user 0 "$package" | tr -d '\r' | grep -Fxq "package:$package" &&
    [ ! -f "$previous/system/app/GoogleDialer/GoogleDialer.apk" ] &&
    [ ! -f "$previous/system/product/app/GoogleDialer/GoogleDialer.apk" ] &&
    [ ! -f "$previous/system/priv-app/GoogleDialer/GoogleDialer.apk" ] &&
    [ ! -f "$previous/system/product/priv-app/GoogleDialer/GoogleDialer.apk" ]; then
    ui_print "- Google Phone is already a system app."
else
    paths="$(pm path --user 0 "$package" 2>/dev/null | tr -d '\r')"
    if [ -z "$paths" ]; then
        ui_print "- Installed the Google Phone framework."
        ui_print "- Reboot, then install Google Phone from Google Play."
    else
        ui_print "- Verifying the Google Phone signing certificate."
        verifier="$MODPATH/dialer-package.jar"
        chmod 0444 "$verifier" || abort "! Could not prepare the package verifier."
        package_info="$(CLASSPATH="$verifier" /system/bin/app_process /system/bin DialerPackage)" ||
            abort "! Could not verify the installed Google Phone package."
        verified_paths="$(printf '%s\n' "$package_info" | sed -n '/^package:\//p' | sort)"
        [ "$(printf '%s\n' "$paths" | sort)" = "$verified_paths" ] ||
            abort "! Google Phone APK paths changed; retry installation."
        requested="$(printf '%s\n' "$package_info" |
            sed -n 's/^permission:\([A-Za-z0-9_][A-Za-z0-9_.]*\)$/\1/p' | sort -u)"
        [ -n "$requested" ] || abort "! Could not read Google Phone's requested permissions."
        allowlist="$partition/etc/permissions/privapp-permissions-$package.xml"
        {
            printf '<permissions>\n    <privapp-permissions package="%s">\n' "$package"
            for permission in $requested; do
                printf '        <permission name="%s" />\n' "$permission"
            done
            printf '    </privapp-permissions>\n</permissions>\n'
        } > "$allowlist" || abort "! Could not write the privileged-permission allowlist."

        ui_print "- Copying Google Phone and its APK splits."
        mkdir -p "$app" || abort "! Could not create the Google Phone directory."
        base_dir=
        while IFS= read -r entry; do
            case "$entry" in
                package:/*.apk) apk=${entry#package:} ;;
                *) abort "! Unexpected Google Phone package path." ;;
            esac
            name=${apk##*/}
            case "$name" in
                base.apk|GoogleDialer.apk)
                    base_dir=${apk%/*}
                    name=GoogleDialer.apk
                    ;;
                split_*.apk) ;;
                *) abort "! Unexpected Google Phone APK name: $name" ;;
            esac
            [ -s "$apk" ] && cp "$apk" "$app/$name" ||
                abort "! Could not copy $name."
        done <<EOF
$paths
EOF
        [ -s "$app/GoogleDialer.apk" ] || abort "! Google Phone base APK is missing."
        if [ -d "$base_dir/lib" ]; then
            cp -RL "$base_dir/lib" "$app/" || abort "! Could not copy Google Phone native libraries."
        fi
    fi
fi
rm -f "$MODPATH/dialer-package.jar"

system_context=u:object_r:system_file:s0
set_perm_recursive "$MODPATH/system" 0 0 0755 0644 "$system_context"

# Match the ROM's labels when it uses specific types for system overlay paths.
for subtree in priv-app framework etc etc/permissions; do
    [ -d "$partition/$subtree" ] && [ -d "$mount_point/$subtree" ] || continue
    label="$(/system/bin/ls -Zd "$mount_point/$subtree" 2>/dev/null)"
    context=${label%%[[:space:]]*}
    case "$context" in
        u:object_r:unlabeled:s0) ;;
        u:object_r:*:s0)
            /system/bin/chcon -R "$context" "$partition/$subtree" ||
                abort "! Could not apply the SELinux context for $mount_point/$subtree."
            ;;
    esac
done
