import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "com.google.android.dialer"
LIBRARY = PACKAGE + ".support"
POLICY = "privapp-permissions-google-dialer-module.xml"
MOCK_ANDROID = """
getprop() {
    case "$1" in
        ro.build.version.sdk) echo 37 ;;
        sys.boot_completed) echo 1 ;;
        ro.build.version.oplusrom) echo "${OPLUS:-}" ;;
    esac
}
abort() { echo "$*"; exit 97; }
ui_print() { echo "$*"; }
set_perm_recursive() { [ "$2 $3 $4 $5 $6" = '0 0 0755 0644 u:object_r:system_file:s0' ]; }
pm() {
    case "$*" in
        'list libraries') [ "${LIB:-}" != error ] || return 1
            if [ -n "${LIB:-}" ]; then echo "library:$LIB"; fi ;;
        'list features')
            if [ "${FEATURE:-}" = present ]; then echo 'feature:com.google.android.apps.dialer.SUPPORTED'; fi ;;
        'list packages -s '*)
            if [ "${SYSTEM_APP:-}" = yes ]; then echo 'package:com.google.android.dialer'; fi ;;
        'list packages '*)
            if [ "${APP:-}" = present ]; then echo 'package:com.google.android.dialer'; fi ;;
        'path '*)
            printf 'package:%s\\n' "$APK/base.apk" "$APK/split_config.ru.apk" ;;
    esac
}
dumpsys() { echo "  $LIB -> (jar) $ROM/product/framework/$LIB.jar"; }
mock_ls() {
    case "$2" in
        */priv-app*) echo "u:object_r:product_priv_app_file:s0 $2" ;;
        */etc*) echo "u:object_r:product_etc_file:s0 $2" ;;
        *) echo "u:object_r:system_file:s0 $2" ;;
    esac
}
mock_chcon() {
    printf 'context=%s %s\\n' "$2" "$3"
    [ "${FAIL_CONTEXT:-}" != "$2" ]
}
mock_app_process() {
    if [ "$3" = diagnose ]; then
        printf '%s\\n' 'installed=true' 'system=true' 'privileged=true'
    else
        [ "${TRUST:-}" != no ] || return 1
        printf 'package:%s\\n' "$APK/base.apk" "${SPLIT:-$APK/split_config.ru.apk}"
    fi
    printf '%s\\n' \\
        'permission:allow:android.permission.MODIFY_PHONE_STATE:granted' \\
        'permission:deny:android.permission.CAPTURE_AUDIO_OUTPUT:not-granted' \\
        'permission:rom:com.vendor.permission.CALL:evaluated'
}
"""


class ModuleTest(unittest.TestCase):
    def setUp(self):
        fixture = tempfile.TemporaryDirectory()
        self.addCleanup(fixture.cleanup)
        self.root = Path(fixture.name)
        self.staged = self.root / "staged"
        shutil.copytree(ROOT / "module", self.staged)
        (self.staged / "dialer-package.jar").touch()
        self.rom = self.root / "rom"
        self.apk = self.root / "apk"
        self.apk.mkdir()
        (self.apk / "base.apk").write_bytes(b"base")
        (self.apk / "split_config.ru.apk").write_bytes(b"split")
        self.add_partition("product")
        self.add_partition("system")
        self.previous = self.root / "previous"
        self.image = self.root / "image"
        self.env = {
            **os.environ,
            "ROM": str(self.rom),
            "APK": str(self.apk),
            "MODPATH": str(self.staged),
            "BOOTMODE": "true",
            "APP": "present",
        }

    def add_partition(self, name):
        for directory in ("priv-app", "etc/permissions", "framework"):
            (self.rom / name / directory).mkdir(parents=True, exist_ok=True)

    def simulate(self, name):
        source = (ROOT / "module" / name).read_text()
        source = source.replace("/system/bin/app_process", "mock_app_process")
        source = source.replace("/system/bin/ls", "mock_ls").replace("/system/bin/chcon", "mock_chcon")
        source = source.replace("/data/adb/modules/google_dialer", str(self.previous))
        source = source.replace("/data/adb/metamodule/mnt/google_dialer", str(self.image))
        source = source.replace('[ -d "$candidate/', '[ -d "$ROM$candidate/')
        source = source.replace('physical="/$overlay/', 'physical="$ROM/$overlay/')
        source = source.replace('"/product/$relative"', '"$ROM/product/$relative"')
        source = source.replace('"$mount_point/$subtree"', '"$ROM$mount_point/$subtree"')
        source = source.replace('live="$partition/', 'live="$ROM$partition/')
        script = self.staged / "simulate.sh"
        script.write_text(MOCK_ANDROID + source)
        return subprocess.run(["sh", str(script)], env=self.env, text=True, capture_output=True)

    def expect_success(self):
        run = self.simulate("customize.sh")
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        return (self.staged / "layout.state").read_text()

    def test_product_policy_and_labels(self):
        self.env.update(KSU="true", OPLUS="16")
        state = self.expect_success()
        self.assertIn("manager=KernelSU", state)
        self.assertIn("partition=/product", state)
        root = self.staged / "system/product"
        self.assertEqual((root / "priv-app/GoogleDialer/GoogleDialer.apk").read_bytes(), b"base")
        self.assertEqual((root / "priv-app/GoogleDialer/split_config.ru.apk").read_bytes(), b"split")
        entries = ET.parse(root / "etc/permissions" / POLICY).find("privapp-permissions")
        self.assertEqual(entries.attrib["package"], PACKAGE)
        self.assertEqual([(e.tag, e.attrib["name"]) for e in entries], [
            ("permission", "android.permission.MODIFY_PHONE_STATE"),
            ("deny-permission", "android.permission.CAPTURE_AUDIO_OUTPUT"),
        ])
        self.assertTrue((self.staged / "dialer-package.jar").is_file())

    def test_incomplete_product_falls_back_to_system(self):
        (self.rom / "product/priv-app").rmdir()
        self.assertIn("partition=/system", self.expect_success())
        path = self.staged / "system/etc/permissions" / (LIBRARY + ".xml")
        self.assertEqual(ET.parse(path).find("library").attrib["file"], "/system/framework/" + LIBRARY + ".jar")
        self.assertFalse((self.staged / "system/product").exists())

    def test_framework_only(self):
        self.env["APP"] = "missing"
        self.assertIn("app=absent", self.expect_success())
        self.assertFalse((self.staged / "system/product/priv-app").exists())

    def test_stock_app_and_library_remain(self):
        self.env.update(SYSTEM_APP="yes", LIB=LIBRARY, FEATURE="present")
        state = self.expect_success()
        self.assertIn("app=rom", state)
        self.assertIn("library=rom", state)
        self.assertFalse((self.staged / "system/product").exists())

    def test_stock_library_without_feature(self):
        self.env.update(LIB=LIBRARY, FEATURE="missing")
        self.assertIn("feature_xml=overlay", self.expect_success())
        root = self.staged / "system/product"
        self.assertFalse((root / "framework").exists())
        self.assertTrue((root / "etc/permissions/google-dialer-module-feature.xml").exists())

    def test_feature_overlay_survives_upgrade_with_stock_library(self):
        relative = "etc/permissions/google-dialer-module-feature.xml"
        for directory in (self.image, self.rom):
            path = directory / "product" / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"active-feature-overlay")
        self.env.update(LIB=LIBRARY, FEATURE="present")
        self.assertIn("feature_xml=overlay", self.expect_success())
        self.assertTrue((self.staged / "system/product" / relative).is_file())

    def test_metamodule_upgrade_preserves_overlay_ownership(self):
        for relative in (
            "priv-app/GoogleDialer/GoogleDialer.apk",
            "etc/permissions/" + LIBRARY + ".xml",
        ):
            for directory in (self.image, self.rom):
                path = directory / "product" / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b"active-overlay")
        self.env.update(SYSTEM_APP="yes", LIB=LIBRARY)
        state = self.expect_success()
        self.assertIn("app=overlay", state)
        self.assertIn("library=overlay", state)

    def test_rejects_untrusted_package(self):
        self.env["TRUST"] = "no"
        self.assertEqual(self.simulate("customize.sh").returncode, 97)

    def test_rejects_path_mismatch(self):
        self.env["SPLIT"] = str(self.apk / "unverified.apk")
        self.assertEqual(self.simulate("customize.sh").returncode, 97)

    def test_rejects_context_failure(self):
        self.env["FAIL_CONTEXT"] = "u:object_r:product_priv_app_file:s0"
        self.assertEqual(self.simulate("customize.sh").returncode, 97)

    def test_manager_without_mount_reports_missing_overlay(self):
        self.env["KSU"] = "true"
        self.expect_success()
        self.assertEqual(self.simulate("service.sh").returncode, 0)
        log = (self.staged / "diagnostics.log").read_text()
        self.assertIn("overlay_missing=", log)
        self.assertIn("support_library_registered=false", log)

    def test_diagnoses_mounted_ksu_layout(self):
        self.env.update(KSU="true", LIB=LIBRARY, FEATURE="present")
        saved_library = self.env.pop("LIB")
        self.expect_success()
        self.env["LIB"] = saved_library
        (self.staged / "system/product").rename(self.staged / "product")
        shutil.copytree(self.staged / "product", self.rom / "product", dirs_exist_ok=True)
        self.assertEqual(self.simulate("service.sh").returncode, 0)
        log = (self.staged / "diagnostics.log").read_text()
        self.assertIn("mounted=", log)
        self.assertIn("registered_jar_readable=true", log)
        self.assertIn("privileged=true", log)
        self.assertIn("permission:allow:android.permission.MODIFY_PHONE_STATE:granted", log)
        self.assertIn("permission:deny:android.permission.CAPTURE_AUDIO_OUTPUT:not-granted", log)


if __name__ == "__main__":
    unittest.main()
