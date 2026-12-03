#!/system/bin/sh

[ "$BOOTMODE" = true ] || abort "! Install from the Magisk or KernelSU manager in Android."
sdk="$(getprop ro.build.version.sdk)"
case "$sdk" in
    ''|*[!0-9]*) abort "! Could not determine the Android version." ;;
esac
[ "$sdk" -ge 28 ] || abort "! Android 9 or newer is required."

case "${KSU:-false}" in
    true|1)
        manager=KernelSU
        ui_print "- KernelSU-compatible installer. A system mounting backend must be active."
        ;;
    *) manager=Magisk ;;
esac

for pixelify in /data/adb/modules/Pixelify /data/adb/modules/PixelifyNext; do
    if [ -d "$pixelify" ] && [ ! -e "$pixelify/disable" ] && [ ! -e "$pixelify/remove" ]; then
        abort "! Disable Pixelify, reboot, then install Google Dialer."
    fi
done

package=com.google.android.dialer
support=$package.support
previous=/data/adb/modules/google_dialer
allowlist_name=privapp-permissions-google-dialer-module.xml

# Select a complete package-manager partition. Oplus uses the same layout check.
mount_point=
for candidate in /product /system; do
    if [ -d "$candidate/priv-app" ] && [ -d "$candidate/framework" ] &&
        [ -d "$candidate/etc/permissions" ]; then
        mount_point=$candidate
        break
    fi
done
[ -n "$mount_point" ] || abort "! No supported system app partition was found."
partition="$MODPATH/system${mount_point%/system}"
app="$partition/priv-app/GoogleDialer"
ui_print "- Using $mount_point for the overlay."

# A library or system app visible now may belong to our previous module version.
from_previous_module() {
    relative=$1
    for overlay in product system; do
        physical="/$overlay/$relative"
        image="/data/adb/metamodule/mnt/google_dialer/$overlay"
        if [ -f "$previous/$overlay/$relative" ] && cmp -s "$previous/$overlay/$relative" "$physical"; then
            return 0
        fi
        if [ -f "$image/$relative" ] && cmp -s "$image/$relative" "$physical"; then
            return 0
        fi
    done
    [ -f "$previous/system/product/$relative" ] &&
        cmp -s "$previous/system/product/$relative" "/product/$relative" && return 0
    return 1
}

feature_state=rom
libraries="$(pm list libraries)" || abort "! Could not list Android shared libraries."
if printf '%s\n' "$libraries" | tr -d '\r' | grep -Fxq "library:$support" &&
    ! from_previous_module "etc/permissions/$support.xml"; then
    library_state=rom
    rm -rf "$MODPATH/system/product"
    ui_print "- Keeping the ROM's registered Dialer support library."
    features="$(pm list features)" || abort "! Could not list Android system features."
    if from_previous_module etc/permissions/google-dialer-module-feature.xml ||
        ! printf '%s\n' "$features" | tr -d '\r' | grep -Fxq 'feature:com.google.android.apps.dialer.SUPPORTED'; then
        feature_state=overlay
        mkdir -p "$partition/etc/permissions" || abort "! Could not create the feature overlay."
        printf '<permissions>\n    <feature name="com.google.android.apps.dialer.SUPPORTED" />\n</permissions>\n' \
            > "$partition/etc/permissions/google-dialer-module-feature.xml" ||
            abort "! Could not write the Google Phone compatibility feature."
    fi
else
    library_state=overlay
    feature_state=bundled
    if [ "$mount_point" = /system ]; then
        mkdir -p "$partition/etc/permissions" "$partition/framework" ||
            abort "! Could not create the system overlay."
        mv "$MODPATH/system/product/framework/$support.jar" "$partition/framework/" ||
            abort "! Could not move the Dialer support library."
        sed 's@/product/framework/@/system/framework/@' \
            "$MODPATH/system/product/etc/permissions/$support.xml" > "$partition/etc/permissions/$support.xml" ||
            abort "! Could not update the Dialer library path."
        rm -rf "$MODPATH/system/product"
    fi
fi

app_state=absent
verifier="$MODPATH/dialer-package.jar"
chmod 0444 "$verifier" || abort "! Could not prepare the package verifier."
installed="$(pm list packages --user 0 "$package")" || abort "! Could not query installed packages."
if printf '%s\n' "$installed" | tr -d '\r' | grep -Fxq "package:$package"; then
    system_packages="$(pm list packages -s --user 0 "$package")" ||
        abort "! Could not query system packages."
    if printf '%s\n' "$system_packages" | tr -d '\r' | grep -Fxq "package:$package" &&
        ! from_previous_module priv-app/GoogleDialer/GoogleDialer.apk &&
        ! from_previous_module app/GoogleDialer/GoogleDialer.apk; then
        app_state=rom
        ui_print "- Keeping the Google Phone package supplied by the ROM."
    else
        app_state=overlay
        ui_print "- Verifying Google Phone and reading its privileged permissions."
        car_service="$(getprop ro.android.car.carservice.package)"
        package_info="$(CLASSPATH="$verifier" /system/bin/app_process /system/bin DialerPackage install "$car_service")" ||
            abort "! Could not verify the installed Google Phone package or its permission metadata."
        paths="$(pm path --user 0 "$package")" || abort "! Could not query Google Phone's APK paths."
        verified_paths="$(printf '%s\n' "$package_info" | sed -n '/^package:\//p' | sort)"
        [ -n "$verified_paths" ] && [ "$(printf '%s\n' "$paths" | tr -d '\r' | sort)" = "$verified_paths" ] ||
            abort "! Google Phone APK paths changed; retry installation."

        mkdir -p "$app" "$partition/etc/permissions" || abort "! Could not create the app overlay."
        printf '%s\n' "$package_info" | awk -F: -v package="$package" '
            BEGIN { print "<permissions>"; print "    <privapp-permissions package=\"" package "\">" }
            $1 == "permission" && ($2 == "allow" || $2 == "deny") {
                if ($3 !~ /^[A-Za-z0-9_][A-Za-z0-9_.]*$/ || NF != 4) {
                    invalid = 1
                    next
                }
                if (!seen[$3]++) {
                    element = ($2 == "allow" ? "permission" : "deny-permission")
                    printf "        <%s name=\"%s\" />\n", element, $3
                }
            }
            END {
                print "    </privapp-permissions>"; print "</permissions>"
                if (invalid) exit 1
            }
        ' > "$partition/etc/permissions/$allowlist_name" ||
            abort "! Could not write the privileged-permission policy."

        base="$(printf '%s\n' "$package_info" | sed -n 's/^package://p' | head -n 1)"
        base_dir=${base%/*}
        while IFS= read -r entry; do
            apk=${entry#package:}
            [ "${apk%/*}" = "$base_dir" ] || abort "! APK splits do not share the base directory."
            if [ "$apk" = "$base" ]; then
                name=GoogleDialer.apk
            else
                name=${apk##*/}
                case "$name" in
                    split_*.apk) ;;
                    *) abort "! Unexpected Google Phone split APK name: $name" ;;
                esac
            fi
            [ -s "$apk" ] && cp "$apk" "$app/$name" || abort "! Could not copy $name."
        done <<EOF_PATHS
$verified_paths
EOF_PATHS
        [ -s "$app/GoogleDialer.apk" ] || abort "! Google Phone base APK is missing."
        if [ -d "$base_dir/lib" ]; then
            [ -z "$(find "$base_dir/lib" -type l -print -quit)" ] ||
                abort "! Unexpected link in the Google Phone native library directory."
            cp -R "$base_dir/lib" "$app/" || abort "! Could not copy Google Phone native libraries."
        fi
    fi
else
    ui_print "- Reboot, then install Google Phone from Google Play and reinstall the module."
fi

{
    printf 'manager=%s\n' "$manager"
    printf 'partition=%s\n' "$mount_point"
    printf 'app=%s\n' "$app_state"
    printf 'library=%s\n' "$library_state"
    printf 'feature_xml=%s\n' "$feature_state"
} > "$MODPATH/layout.state" || abort "! Could not save the selected layout."
chmod 0600 "$MODPATH/layout.state" || abort "! Could not protect module state."

if [ -d "$partition" ]; then
    set_perm_recursive "$MODPATH/system" 0 0 0755 0644 u:object_r:system_file:s0 ||
        abort "! Could not set the overlay file permissions."
    # Label only our staged files, using the corresponding live ROM directory.
    for subtree in . priv-app framework etc etc/permissions; do
        [ -d "$partition/$subtree" ] && [ -d "$mount_point/$subtree" ] || continue
        label="$(/system/bin/ls -ZdL "$mount_point/$subtree" 2>/dev/null)"
        context=${label%%[[:space:]]*}
        case "$context" in
            u:object_r:unlabeled:s0) ;;
            u:object_r:*:s0)
                /system/bin/chcon -R "$context" "$partition/$subtree" ||
                    abort "! Could not apply the SELinux context for $mount_point/$subtree."
                ;;
        esac
    done
fi
