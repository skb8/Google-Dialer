#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
version="$(sed -n 's/^version=//p' module/module.prop)"
[[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]

sh -n module/customize.sh
sh -n module/META-INF/com/google/android/update-binary
unzip -tqq module/system/product/framework/com.google.android.dialer.support.jar

mkdir -p dist
build_dir="$(mktemp -d "$PWD/dist/.build.XXXXXX")"
trap 'rm -rf -- "$build_dir"' EXIT
archive="$build_dir/Google-Dialer-$version.zip"
(
    cd module
    zip -qrX "$archive" META-INF module.prop customize.sh system LICENSE
)
unzip -tqq "$archive"
mv -f -- "$archive" dist/
printf '%s\n' "dist/${archive##*/}"
