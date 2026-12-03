#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
version="$(sed -n 's/^version=//p' module/module.prop)"
[[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]

sh -n module/customize.sh
sh -n module/service.sh
sh -n module/META-INF/com/google/android/update-binary
unzip -tqq module/system/product/framework/com.google.android.dialer.support.jar

mkdir -p dist
build_dir="$(mktemp -d "$PWD/dist/.build.XXXXXX")"
trap 'rm -rf -- "$build_dir"' EXIT
archive="$build_dir/Google-Dialer-$version.zip"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
d8="${D8:-$sdk/build-tools/37.0.0/d8}"
if [[ ! -x "$d8" ]]; then
    printf '%s\n' 'Install Android SDK Build Tools 37.0.0 or set D8 to the d8 executable.' >&2
    exit 1
fi
javac --release 8 -d "$build_dir" tools/DialerPackage.java
"$d8" --min-api 28 --output "$build_dir/dialer-package.jar" "$build_dir/DialerPackage.class"
unzip -tqq "$build_dir/dialer-package.jar"
(
    cd module
    zip -qrX "$archive" META-INF module.prop customize.sh service.sh system LICENSE
)
zip -qjX "$archive" "$build_dir/dialer-package.jar"
unzip -tqq "$archive"
mv -f -- "$archive" dist/
printf '%s\n' "dist/${archive##*/}"
