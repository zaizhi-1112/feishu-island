#!/usr/bin/env python3
"""Prepare a signed Sparkle full update and, when useful, a delta from the last Mac release.

Only --publish writes to GitHub. Signing uses the existing local Keychain account.
"""
import argparse
import hashlib
import html
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from urllib.parse import unquote
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
REPO = 'zaizhi-1112/feishu-island'
KEY_ACCOUNT = 'feishu-island-release'
NS = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
MAC_TAG = re.compile(r'v([0-9]+(?:\.[0-9]+)+)-build([1-9][0-9]*)')


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def sparkle(tool, *args):
    scratch = Path(os.getenv('ISLAND_SCRATCH_PATH', ROOT / '.build'))
    return run(str(scratch / 'artifacts/sparkle/Sparkle/bin' / tool), '--account', KEY_ACCOUNT, *args)


def artifact_prefix(tag):
    return f'https://github.com/{REPO}/releases/download/{tag}/'


def release_tag(version, build):
    tag = f'v{version}-build{build}'
    if not MAC_TAG.fullmatch(tag):
        raise ValueError('Invalid Mac version or build')
    return tag


def previous_release(build):
    # Only public stable releases are eligible. An empty successful listing is a first release.
    tags = run('gh', 'api', '--paginate', f'repos/{REPO}/releases?per_page=100',
               '--jq', '.[] | select(.draft == false and .prerelease == false) | .tag_name')
    candidates = [tag for tag in tags.splitlines() if MAC_TAG.fullmatch(tag)]
    if not candidates:
        return None
    latest = max(candidates, key=lambda tag: int(MAC_TAG.fullmatch(tag)[2]))
    if int(MAC_TAG.fullmatch(latest)[2]) >= int(build):
        raise ValueError('New Mac build must be newer than every published stable build')
    return latest


def single_item(feed, tag):
    xml = ET.parse(feed)
    items = xml.findall('./channel/item')
    if len(items) != 1:
        raise ValueError('Expected one update in the signed feed')
    item = items[0]
    if release_tag(item.findtext(NS + 'shortVersionString'), item.findtext(NS + 'version')) != tag:
        raise ValueError('Signed feed version differs from the release tag')
    return item


def verify_enclosure(enclosure, tag, path):
    if enclosure is None or enclosure.get('url') != artifact_prefix(tag) + path.name:
        raise ValueError('Update points to an unexpected release asset')
    if path.is_symlink() or not path.is_file() or str(path.stat().st_size) != enclosure.get('length'):
        raise ValueError('Update asset missing or length changed')
    signature = enclosure.get(NS + 'edSignature')
    if not signature:
        raise ValueError('Unsigned update asset')
    sparkle('sign_update', '--verify', str(path), signature)


def fetch_previous(tag, inputs):
    version, build = MAC_TAG.fullmatch(tag).groups()
    # Store the old feed outside the archive scan. Its enclosures may be from another tag.
    metadata = inputs / 'previous'
    metadata.mkdir()
    feed = metadata / 'appcast.xml'
    installer = inputs / f'feishu-island-{version}-build{build}-arm64.dmg'
    for path in [feed, installer]:
        run('gh', 'release', 'download', tag, '--repo', REPO, '--pattern', path.name, '--output', str(path))
    sparkle('sign_update', '--verify', str(feed))
    verify_enclosure(single_item(feed, tag).find('enclosure'), tag, installer)


def delta_name(build, origin):
    if not re.fullmatch(r'[1-9][0-9]*', origin or '') or int(origin) >= int(build):
        raise ValueError('Invalid delta source build')
    return f'feishu-island-build{build}-from{origin}-arm64.delta'


def collect_generated_delta(feed, tag, inputs, baseline):
    item = single_item(feed, tag)
    enclosures = item.findall(NS + 'deltas/enclosure')
    if not enclosures:
        return
    if len(enclosures) != 1 or not baseline:
        raise ValueError('Unexpected delta count or missing source release')
    enclosure = enclosures[0]
    origin = enclosure.get(NS + 'deltaFrom')
    if origin != MAC_TAG.fullmatch(baseline)[2]:
        raise ValueError('Generated delta does not match the verified source build')
    prefix = artifact_prefix(tag)
    url = enclosure.attrib['url']
    if not url.startswith(prefix):
        raise ValueError('Unexpected generated delta URL')
    name = unquote(url[len(prefix):])
    if name != Path(name).name or not name.endswith('.delta'):
        raise ValueError('Invalid generated delta filename')
    source = inputs / name
    if not source.is_file() or source.is_symlink():
        raise ValueError('Missing generated delta')
    # Sparkle uses the localized .app name; upload a predictable ASCII asset to GitHub.
    dest = feed.parent / delta_name(MAC_TAG.fullmatch(tag)[2], origin)
    shutil.copy2(source, dest)
    xml = feed.read_text()
    old_attr = 'url="' + url + '"'
    if xml.count(old_attr) != 1:
        raise ValueError('Ambiguous generated delta URL')
    feed.write_text(xml.replace(old_attr, 'url="' + prefix + dest.name + '"'))
    sparkle('sign_update', str(feed))


def verify_update(directory, tag, installer):
    feed = directory / 'appcast.xml'
    sparkle('sign_update', '--verify', str(feed))
    item = single_item(feed, tag)
    if len(item.findall('enclosure')) != 1:
        raise ValueError('Full installer fallback is required')
    verify_enclosure(item.find('enclosure'), tag, installer)
    files = [installer, feed, directory / 'SHA256SUMS', directory / 'manifest.json', directory / 'installation-guide.html']
    deltas = item.findall(NS + 'deltas/enclosure')
    if len(deltas) > 1:
        raise ValueError('Unexpected number of signed deltas')
    for enclosure in deltas:
        path = directory / delta_name(MAC_TAG.fullmatch(tag)[2], enclosure.get(NS + 'deltaFrom'))
        verify_enclosure(enclosure, tag, path)
        files.append(path)
    if any(path.is_symlink() or not path.is_file() for path in files):
        raise ValueError('Missing or linked release asset')
    return files


def prepare(manifest, output, full_only=False):
    data = json.loads(manifest.read_text())
    version, build = str(data['version']), str(data['build'])
    tag = release_tag(version, build)
    name = data['archive']
    if name != f'feishu-island-{version}-build{build}-arm64.dmg':
        raise ValueError('Expected the audited arm64 installer for this version')
    dmg = manifest.parent / name
    digest = hashlib.sha256(dmg.read_bytes()).hexdigest()
    if data.get('sha256') != digest:
        raise ValueError('Installer differs from the audited package manifest')
    baseline = None if full_only else previous_release(build)
    output.mkdir(parents=True, exist_ok=False)
    inputs = output / '.sparkle-inputs'
    inputs.mkdir(mode=0o700)
    if baseline:
        fetch_previous(baseline, inputs)
    target = output / name
    shutil.copy2(dmg, target)
    os.link(target, inputs / name)
    (output / 'SHA256SUMS').write_text(digest + '  ' + name + '\n')
    shutil.copy2(manifest, output / 'manifest.json')
    shutil.copy2(ROOT / 'Distribution/开始使用.html', output / 'installation-guide.html')
    notes = (ROOT / 'Distribution/release-notes.md').read_text().strip()
    (inputs / (dmg.stem + '.html')).write_text(''.join('<p>' + html.escape(p) + '</p>' for p in notes.split('\n\n')))
    feed = output / 'appcast.xml'
    sparkle('generate_appcast', '--versions', build, '--maximum-deltas', '1' if baseline else '0',
            '--embed-release-notes', '--download-url-prefix', artifact_prefix(tag), '-o', str(feed), str(inputs))
    collect_generated_delta(feed, tag, inputs, baseline)
    files = verify_update(output, tag, target)
    return {'tag': tag, 'version': version, 'build': build, 'sha256': digest, 'directory': str(output),
            'baseline': baseline, 'files': [str(path) for path in files]}


def publish(prepared):
    if subprocess.check_output(['git', 'status', '--porcelain'], cwd=ROOT, text=True).strip():
        raise ValueError('Commit and review source before publishing')
    commit = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
    directory = Path(prepared['directory']).resolve()
    manifest = json.loads((directory / 'manifest.json').read_text())
    version, build = str(manifest['version']), str(manifest['build'])
    tag = release_tag(version, build)
    if prepared['tag'] != tag or manifest['archive'] != f'feishu-island-{version}-build{build}-arm64.dmg':
        raise ValueError('Prepared release differs from the installer version')
    installer = directory / manifest['archive']
    if hashlib.sha256(installer.read_bytes()).hexdigest() != manifest['sha256']:
        raise ValueError('Prepared installer changed')
    files = verify_update(directory, tag, installer)
    if set(map(str, files)) != set(prepared['files']):
        raise ValueError('Only the reviewed release files may be uploaded')
    previous = previous_release(build)
    if prepared.get('baseline') and prepared['baseline'] != previous:
        raise ValueError('A newer baseline was published; prepare the update again')
    existing = subprocess.run(['gh', 'release', 'view', tag, '--repo', REPO], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if existing.returncode == 0:
        raise ValueError('Release exists; inspect its state before retrying to avoid duplicate publication')
    notes = directory / 'release-notes.md'
    notes.write_text((ROOT / 'Distribution/release-notes.md').read_text())
    run('gh', 'release', 'create', tag, '--repo', REPO, '--target', commit, '--draft', '--title',
        f'一切在岛 {version} · build{build}', '--notes-file', str(notes))
    run('gh', 'release', 'upload', tag, '--repo', REPO, *map(str, files))
    actual = json.loads(run('gh', 'release', 'view', tag, '--repo', REPO, '--json', 'assets,isDraft'))
    remote = {a['name']: a.get('digest') for a in actual['assets']}
    expected = {path.name: 'sha256:' + hashlib.sha256(path.read_bytes()).hexdigest() for path in files}
    if not actual['isDraft'] or remote != expected:
        raise ValueError('Draft asset names or digests differ; inspect before publication')
    if previous_release(build) != previous:
        raise ValueError('Another release appeared; inspect the draft before publication')
    run('gh', 'release', 'edit', tag, '--repo', REPO, '--draft=false', '--latest')
    return f'https://github.com/{REPO}/releases/tag/{tag}'


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--manifest', type=Path)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--prepared', type=Path)
    parser.add_argument('--full-only', action='store_true', help='Prepare a full-only update without downloading a baseline')
    parser.add_argument('--publish', action='store_true')
    args = parser.parse_args()
    if args.prepared:
        result = json.loads(args.prepared.read_text())
    else:
        if args.manifest is None or args.output is None:
            parser.error('--manifest and --output are required for preparation')
        result = prepare(args.manifest.resolve(), args.output.resolve(), args.full_only)
        (args.output / 'prepared.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    if args.publish:
        print(publish(result))
    else:
        print(json.dumps(result, ensure_ascii=False, indent=2))
