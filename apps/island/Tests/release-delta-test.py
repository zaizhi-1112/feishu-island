#!/usr/bin/env python3
"""Offline Sparkle release rehearsal. Run with SPARKLE_BIN and an Ed25519-capable OPENSSL on macOS."""
import base64
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
from unittest import TestCase, main
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[1] / 'scripts'
SPEC = importlib.util.spec_from_file_location('release', SCRIPTS / 'release-github-update.py')
release = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(release)


class ReleaseChecks(TestCase):
    def test_stable_mac_selection_and_downgrade_guard(self):
        with patch.object(release, 'run', return_value='v0.12.9-build9\nv1.0-windows\nv0.12.7-build7'):
            self.assertEqual(release.previous_release('10'), 'v0.12.9-build9')
            with self.assertRaises(ValueError):
                release.previous_release('9')
        with patch.object(release, 'run', return_value=''):
            self.assertIsNone(release.previous_release('1'))
        with patch.object(release, 'run', side_effect=OSError('offline')):
            with self.assertRaises(OSError):
                release.previous_release('11')

    def test_signed_full_and_delta_from_public_release_fixture(self):
        tool_dir = Path(os.environ.get('SPARKLE_BIN', release.ROOT / '.build/artifacts/sparkle/Sparkle/bin'))
        openssl = os.environ.get('OPENSSL', 'openssl')
        self.assertTrue((tool_dir / 'generate_appcast').is_file(), 'Set SPARKLE_BIN to the Sparkle 2.10.1 bin directory')
        # A new seed stays in memory, away from the product signing account and command line.
        key = subprocess.check_output([openssl, 'genpkey', '-algorithm', 'ED25519', '-outform', 'DER'])
        pub = subprocess.check_output([openssl, 'pkey', '-inform', 'DER', '-pubout', '-outform', 'DER'], input=key)
        secret = base64.b64encode(key[-32:])

        def test_sparkle(tool, *args):
            result = subprocess.run([tool_dir / tool, '--ed-key-file', '-', *args], input=secret,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if result.returncode:
                raise ValueError(result.stdout.decode(errors='replace'))

        # Preserve test artifacts for local inspection. No GitHub or product Keychain access.
        folder = Path(tempfile.mkdtemp(prefix='island-update-rehearsal-'))
        payload = os.urandom(256 * 1024)
        manifests = []
        for build in ('1', '2'):
            version = '0.0.' + build
            src = folder / build
            content = src / 'volume' / '差分测试.app' / 'Contents'
            (content / 'MacOS').mkdir(parents=True)
            (content / 'Resources').mkdir()
            shutil.copy('/usr/bin/true', content / 'MacOS/Fixture')
            (content / 'Resources/content').write_bytes(payload)
            (content / 'Info.plist').write_bytes(plistlib.dumps({
                'CFBundleIdentifier': 'test.island.synthetic.release', 'CFBundleName': '差分测试',
                'CFBundlePackageType': 'APPL', 'CFBundleExecutable': 'Fixture', 'CFBundleVersion': build,
                'CFBundleShortVersionString': version, 'LSMinimumSystemVersion': '15.0',
                'SUFeedURL': 'https://example.invalid/appcast.xml',
                'SUPublicEDKey': base64.b64encode(pub[-32:]).decode(), 'SURequireSignedFeed': True}))
            subprocess.run(['codesign', '--force', '--sign', '-', str(content.parent)], check=True, capture_output=True)
            dmg = src / f'feishu-island-{version}-build{build}-arm64.dmg'
            subprocess.run(['hdiutil', 'create', '-quiet', '-volname', 'DeltaFixture', '-format', 'UDZO',
                            '-fs', 'HFS+', '-srcfolder', str(src / 'volume'), str(dmg)], check=True)
            manifest = src / 'package-manifest.json'
            manifest.write_text(json.dumps({'version': version, 'build': build, 'archive': dmg.name,
                                            'sha256': hashlib.sha256(dmg.read_bytes()).hexdigest()}))
            manifests.append(manifest)

        first = folder / 'first'
        second = folder / 'second'
        with patch.object(release, 'sparkle', side_effect=test_sparkle):
            with patch.object(release, 'run', return_value=''):
                clean = release.prepare(manifests[0], first)
            self.assertIsNone(clean['baseline'])
            self.assertFalse(any(path.endswith('.delta') for path in clean['files']))

            def fake_github(*args):
                if args[:2] == ('gh', 'api'):
                    return clean['tag']
                self.assertEqual(args[:4], ('gh', 'release', 'download', clean['tag']))
                src = first / args[args.index('--pattern') + 1]
                shutil.copy2(src, args[args.index('--output') + 1])

            with patch.object(release, 'run', side_effect=fake_github):
                upgrade = release.prepare(manifests[1], second)
            delta = second / 'feishu-island-build2-from1-arm64.delta'
            self.assertIn(str(delta), upgrade['files'])
            self.assertLess(delta.stat().st_size, Path(upgrade['files'][0]).stat().st_size)
            patched = folder / 'patched.app'
            subprocess.run([tool_dir / 'BinaryDelta', 'apply', str(folder / '1/volume/差分测试.app'),
                            str(patched), str(delta)], check=True, capture_output=True)
            expected = folder / '2/volume/差分测试.app'
            for path in expected.rglob('*'):
                if path.is_file():
                    self.assertEqual(path.read_bytes(), (patched / path.relative_to(expected)).read_bytes())
            subprocess.run(['codesign', '--verify', '--strict', str(patched)], check=True)
            # Run draft creation/promotion through a local recorder. Network access is never enabled here.
            for matching_assets in (True, False):
                calls = []

                def fake_publish(*args):
                    calls.append(args)
                    if args[:2] == ('gh', 'api'):
                        return clean['tag']
                    if args[:3] == ('gh', 'release', 'view'):
                        assets = [{'name': Path(path).name, 'digest': 'sha256:' + hashlib.sha256(Path(path).read_bytes()).hexdigest()}
                                  for path in upgrade['files']]
                        if not matching_assets:
                            assets[-1]['digest'] = ''
                        return json.dumps({'isDraft': True, 'assets': assets})
                    return ''

                # Verification uses real tools before entering the external publication boundary.
                verified = release.verify_update(second, upgrade['tag'], Path(upgrade['files'][0]))
                with patch.object(release, 'run', side_effect=fake_publish), \
                     patch.object(release, 'verify_update', return_value=verified), \
                     patch.object(subprocess, 'check_output', side_effect=['', 'fixture-commit']), \
                     patch.object(subprocess, 'run', return_value=subprocess.CompletedProcess([], 1)):
                    if matching_assets:
                        release.publish(upgrade)
                    else:
                        with self.assertRaisesRegex(ValueError, 'Draft asset'):
                            release.publish(upgrade)
                uploaded = next(c for c in calls if c[:3] == ('gh', 'release', 'upload'))
                self.assertEqual(set(uploaded[6:]), set(upgrade['files']))
                self.assertEqual(any(c[:3] == ('gh', 'release', 'edit') for c in calls), matching_assets)

            # Tamper without changing length: verification must reject altered bytes.
            data = delta.read_bytes()
            delta.write_bytes(bytes([data[0] ^ 1]) + data[1:])
            with self.assertRaises(ValueError):
                release.verify_update(second, upgrade['tag'], Path(upgrade['files'][0]))


if __name__ == '__main__':
    main()
