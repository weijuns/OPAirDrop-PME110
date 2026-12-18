#!/usr/bin/env python3
"""Exercise the real installer in an isolated filesystem; never invokes adb/root."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


class MigrationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.mod = self.root/'package'
        shutil.copytree(ROOT/'module', self.mod)
        # Relocate every absolute device path before running any shell code.
        for file in self.mod.rglob('*'):
            if file.suffix in ('.sh', '.txt'):
                file.write_text(file.read_text().replace('/data/', str(self.root)+'/data/')
                                .replace('/product/', str(self.root)+'/product/')
                                .replace('/my_product/', str(self.root)+'/my_product/')
                                .replace('/system/bin/pm ', 'pm ')
                                .replace('/system/bin/dumpsys ', 'dumpsys '))
        old = self.root/'data/adb/modules'
        for name in ['com.fei_ke.unlockcngms', 'mosey_pme110', 'mosey_stack_pme110']:
            (old/name).mkdir(parents=True)
            (old/name/'module.prop').write_text(f'id={name}\n')
        (old/'mosey_stack_pme110/uninstall.sh').write_text('# obsolete global cleanup\nexit 99\n')
        app = self.root/'product/priv-app/MoseyApp'
        app.mkdir(parents=True)
        inputs = {
            'ac3b59b776570aa673aed462bd7dbb08cc1486adea5f5f884f848230ddf6a4be': app/'base.apk',
            'cd2213488b5fa107966755c3dfcb435c85a06d94549c7965a83d5bca5932b49c': app/'split_config.arm64_v8a.apk',
            '1170711ad580850869de8e52934b2331abb3ab6fd08dceb84ac986c0daf93b5f': app/'split_config.en.apk',
            'a1a1f058353547ec199888124e58bbc1821a0634076effe82937a6c06a59babd': app/'split_config.xxhdpi.apk',
            'c56a69c00500d3bf91063560e2452b4d6e216ff63b659831b3cae2f01e75d827': self.root/'data/moapp/mosey_server',
            'ec8f58c686046788bacb628793c83c28f7659e524cf23afaf5511bf32af5447a': self.root/'data/moapp/lib64/libmosey_daemon_ffi.so',
        }
        for original, path in inputs.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f'fixture {path.name}')
            for name in ['customize.sh', 'bin/common.sh']:
                file = self.mod/name
                file.write_text(file.read_text().replace(original, sha(path)))
        self.original_bridge = self.root/'bridge.apk'
        self.original_bridge.write_bytes(b'existing bridge')
        db = self.root/'data/adb/lspd/config/modules_config.db'
        db.parent.mkdir(parents=True)
        db.touch()
        config = self.root/'data/adb/hybrid-mount/config.toml'
        config.parent.mkdir(parents=True)
        config.write_text('[global]\n')
        xml = self.root/'my_product/etc/permissions/oplus_google_cn_gms_features.xml'
        xml.parent.mkdir(parents=True)
        xml.write_text('<permissions><feature name="cn.google.services"/><feature name="keep.me"/></permissions>')
        (self.mod/'bin/gms-paths.txt').write_text(str(xml)+'\n')
        self.environment = os.environ | dict(MODPATH=str(self.mod), BOOTMODE='true',
            TEST_MODEL='PME110', TEST_KERNEL='6.12.69-android16-6-g242e1a07f878-ab15865446-4k')
        self.wrapper = self.root/'run.sh'
        self.wrapper.write_text('''#!/bin/sh
ui_print() { echo "$@"; }
abort() { echo "ABORT: $*"; exit 1; }
set_perm() { :; }
set_perm_recursive() { :; }
getprop() { case "$1" in ro.product.model) echo "$TEST_MODEL";; ro.board.platform) echo mt6993;; esac; }
uname() { echo "$TEST_KERNEL"; }
pm() {
    [ "$1" = path ] || exit 99
    case "$2" in
        com.google.android.mosey) echo "package:$MODPATH/product/priv-app/MoseyApp/base.apk" ;;
        com.tlsu.oshareairdrop) [ -z "$TEST_BRIDGE" ] || echo "package:$TEST_BRIDGE" ;;
    esac
}
cmd() { echo "package:com.google.android.mosey versionCode:${TEST_MOSEY:-27391}"; }
dumpsys() { echo 'Hidden system packages: versionCode=27391 minSdk=36'; }
. "$MODPATH/customize.sh"
''')
        self.environment['TEST_BRIDGE'] = str(self.original_bridge)
        self.refresh_sums()

    def tearDown(self):
        self.temp.cleanup()

    def refresh_sums(self):
        files = sorted(p for p in self.mod.rglob('*') if p.is_file() and p.name != 'SHA256SUMS')
        (self.mod/'SHA256SUMS').write_text(''.join(f'{sha(p)}  {p.relative_to(self.mod)}\n' for p in files))

    def run_installer(self):
        return subprocess.run(['sh', str(self.wrapper)], env=self.environment, text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def assert_old_untouched(self):
        old = self.root/'data/adb/modules'
        for id in ['com.fei_ke.unlockcngms', 'mosey_pme110', 'mosey_stack_pme110']:
            self.assertFalse((old/id/'remove').exists())
            self.assertFalse((old/id/'disable').exists())

    def test_backup_runtime_import_and_retirement(self):
        result = self.run_installer()
        self.assertEqual(result.returncode, 0, result.stdout)
        state = self.root/'data/adb/opairshare_pme110'
        backup = Path((state/'latest-backup').read_text().strip())
        self.assertEqual((backup/'bridge.apk').read_bytes(), b'existing bridge')
        self.assertTrue((backup/'backup-complete').is_file())
        self.assertTrue((backup/'mosey_stack_pme110/uninstall.sh').is_file())
        self.assertFalse((self.root/'data/adb/modules/mosey_stack_pme110/uninstall.sh').exists())
        self.assertTrue((self.root/'data/adb/modules/mosey_stack_pme110/uninstall.sh.pre-unify').exists())
        for id in ['com.fei_ke.unlockcngms', 'mosey_pme110', 'mosey_stack_pme110']:
            self.assertTrue((backup/id/'module.prop').exists())
            self.assertTrue((self.root/'data/adb/modules'/id/'remove').exists())
        imported = self.mod/'gms'/str(self.root).lstrip('/')/'my_product/etc/permissions/oplus_google_cn_gms_features.xml'
        self.assertIn('keep.me', imported.read_text())
        self.assertNotIn('cn.google.services', imported.read_text())
        self.assertTrue((self.mod/'runtime/mosey_server').is_file())
        self.assertTrue((self.mod/'runtime/lib64/libmosey_daemon_ffi.so').is_file())
        self.assertEqual((self.mod/'runtime/mosey_server').read_text(), 'fixture mosey_server')
        self.assertEqual((self.mod/'runtime/lib64/libmosey_daemon_ffi.so').read_text(),
                         'fixture libmosey_daemon_ffi.so')

    def test_first_install_without_existing_bridge(self):
        self.environment['TEST_BRIDGE'] = ''
        result = self.run_installer()
        self.assertEqual(result.returncode, 0, result.stdout)
        state = self.root/'data/adb/opairshare_pme110'
        backup = Path((state/'latest-backup').read_text().strip())
        self.assertTrue((backup/'backup-complete').is_file())
        self.assertFalse((backup/'bridge.apk').exists())

    def test_new_kernel_installs_mosey_60715(self):
        self.environment['TEST_KERNEL'] = '6.12.69-android16-6-gb1d12d482d76-ab16966461-4k'
        self.environment['TEST_MOSEY'] = '60715'
        result = self.run_installer()
        self.assertEqual(result.returncode, 0, result.stdout)
        for id in ['com.fei_ke.unlockcngms', 'mosey_pme110', 'mosey_stack_pme110']:
            self.assertTrue((self.root/'data/adb/modules'/id/'remove').exists())
        imported = self.mod/'gms'/str(self.root).lstrip('/')/'my_product/etc/permissions/oplus_google_cn_gms_features.xml'
        self.assertNotIn('cn.google.services', imported.read_text())

    def test_new_kernel_rejects_hidden_old_mosey(self):
        self.environment['TEST_KERNEL'] = '6.12.69-android16-6-gb1d12d482d76-ab16966461-4k'
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('27391', result.stdout)
        self.assert_old_untouched()

    def test_reinstall_preserves_first_clean_backup(self):
        first = self.run_installer()
        self.assertEqual(first.returncode, 0, first.stdout)
        state = self.root/'data/adb/opairshare_pme110'
        backup = (state/'latest-backup').read_text()
        second = self.run_installer()
        self.assertEqual(second.returncode, 0, second.stdout)
        self.assertEqual((state/'latest-backup').read_text(), backup)
        self.assertTrue((Path(backup.strip())/'mosey_stack_pme110/uninstall.sh').is_file())

    def test_hidden_mosey_cannot_override_active_update(self):
        self.environment['TEST_MOSEY'] = '60715'
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('60715', result.stdout)
        self.assert_old_untouched()

    def test_wrong_kernel_never_retires_old_modules(self):
        self.environment['TEST_KERNEL'] = 'different-kernel'
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assert_old_untouched()

    def test_wrong_daemon_never_retires_old_modules(self):
        (self.root/'data/moapp/mosey_server').write_text('unverified replacement')
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assert_old_untouched()

    def test_package_tampering_never_retires_old_modules(self):
        (self.mod/'module.prop').write_text('tampered')
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assert_old_untouched()

    def test_hash_constants_are_complete_sha256(self):
        text = (ROOT/'module/customize.sh').read_text()
        for value in re.findall(r'check_hash "[^"\n]+" ([a-f0-9]+)', text):
            self.assertEqual(len(value), 64)

    def test_kernel_module_matches_running_kernel(self):
        state = self.root/'selection-state'
        for kernel, mosey, directory in [
            ('6.12.69-android16-6-g242e1a07f878-ab15865446-4k', '27391', '15865446'),
            ('6.12.69-android16-6-gb1d12d482d76-ab16966461-4k', '60715', '16966461'),
        ]:
            probe = subprocess.run(
                ['sh', '-c', 'KERNEL="$1"; uname() { echo "$KERNEL"; }; MODDIR="$2"; STATE="$3"; '
                 '. "$MODDIR/bin/common.sh"; printf "%s %s\\n" "$EXPECTED_MOSEY" "$KERNEL_MODULE"',
                 'probe', kernel, self.mod, state],
                capture_output=True, text=True, check=True)
            self.assertEqual(probe.stdout.strip(), f'{mosey} {self.mod}/kernel/{directory}/mtk_wonder_bind.ko')

    def test_framework_shell_uses_pipes_and_preserves_failures(self):
        probe = 'import os,stat,sys;sys.exit(0 if all(stat.S_ISFIFO(os.fstat(fd).st_mode) for fd in (1,2)) else 42)'
        log = self.root/'private.log'
        with log.open('w') as output:
            direct = subprocess.run([sys.executable, '-c', probe], stdout=output, stderr=subprocess.STDOUT)
        self.assertEqual(direct.returncode, 42)
        wrapper = ['sh', '-c', '. "$1"; shift; run_framework "$@"', 'probe', str(self.mod/'bin/common.sh')]
        with log.open('w') as output:
            captured = subprocess.run(wrapper+[sys.executable, '-c', probe], stdout=output, stderr=subprocess.STDOUT)
        self.assertEqual(captured.returncode, 0)
        with log.open('w') as output:
            failed = subprocess.run(wrapper+['sh','-c','echo out; echo err >&2; exit 7'], stdout=output, stderr=subprocess.STDOUT)
        self.assertEqual(failed.returncode, 7)
        self.assertEqual(log.read_text(), 'out\nerr\n')

    def test_retired_cache_waits_for_mount_release(self):
        state = self.root/'data/adb/opairshare_pme110'
        cache = state/'retired-mounts'
        cache.mkdir(parents=True)
        (cache/'old.apk').write_text('retired')
        (state/'keep.settings').write_text('keep')
        mounts = self.root/'mountinfo'
        mounts.write_text(f'old mount root {cache}/old.apk\n')
        env = self.environment | dict(OPAIR_RETIRED_MOUNTINFO=str(mounts))
        command = ['sh', str(self.mod/'bin/cleanup-retired.sh')]
        busy = subprocess.run(command, env=env, capture_output=True, text=True)
        self.assertEqual(busy.returncode, 0, busy.stderr)
        self.assertTrue((cache/'old.apk').exists())
        mounts.write_text('no retired references\n')
        released = subprocess.run(command, env=env, capture_output=True, text=True)
        self.assertEqual(released.returncode, 0, released.stderr)
        self.assertFalse(cache.exists())
        self.assertEqual((state/'keep.settings').read_text(), 'keep')


if __name__ == '__main__':
    unittest.main(verbosity=2)
