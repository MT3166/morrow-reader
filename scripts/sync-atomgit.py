"""Mirror a published Morrow Reader GitHub release to the AtomGit update repository."""

import argparse
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from urllib.parse import urlsplit


REPO = 'MT3166/morrow-reader'


def atom(method, path, body=None):
    connection = http.client.HTTPSConnection('api.atomgit.com', timeout=30)
    try:
        headers = {'Authorization': 'Bearer ' + os.environ['ATOMGIT_TOKEN'], 'Content-Type': 'application/json'}
        connection.request(method, f'/api/v5/repos/{REPO}/{path}', json.dumps(body).encode() if body else None, headers)
        response = connection.getresponse()
        if response.status == 404 and method == 'GET':
            return None
        if not 200 <= response.status < 300:
            raise SystemExit(f'AtomGit {method} {path}: HTTP {response.status}')
        return json.load(response)
    finally:
        connection.close()


def upload(tag, file):
    ticket = atom('GET', f'releases/{tag}/upload_url?file_name={file.name}')
    url = urlsplit(ticket['url'])
    if url.scheme != 'https' or url.hostname not in ('file.gitcode.com', 'file.atomgit.com'):
        raise SystemExit('Unexpected upload destination')
    connection = http.client.HTTPSConnection(url.hostname, timeout=300)
    try:
        headers = ticket['headers']
        headers['Content-Length'] = str(file.stat().st_size)
        with file.open('rb') as stream:
            connection.request('PUT', url.path + '?' + url.query, stream, headers)
        response = connection.getresponse()
        response.read()
        if not 200 <= response.status < 300:
            raise SystemExit(f'{file.name}: HTTP {response.status}')
    finally:
        connection.close()


def sync(tag, directory):
    source = json.loads(subprocess.check_output(['gh', 'api', f'repos/{REPO}/releases/latest']))
    if source['tag_name'] != tag or source['draft'] or source['prerelease']:
        raise SystemExit('Expected the current stable GitHub release')
    names = [f'MorrowReader-{tag[1:]}-{suffix}' for suffix in (
        'macos-arm64.dmg', 'macos-arm64.zip', 'windows-x64-setup.exe', 'windows-x64-portable.zip')]
    digests = {a['name']: a['digest'] for a in source['assets'] if a['state'] == 'uploaded'}
    if 'latest.yml' in digests:
        names.extend(['latest.yml', names[2] + '.blockmap'])
    names.append('SHA256SUMS.txt')
    if not all(re.fullmatch('sha256:[a-f0-9]{64}', digests.get(name) or '') for name in names):
        raise SystemExit('Incomplete GitHub assets or missing SHA256')
    metadata = dict(name=source['name'], body=(source['body'] or '') +
                    f'\n\n[GitHub 备用下载](https://github.com/{REPO}/releases/tag/{tag})')
    target = atom('GET', f'releases/tags/{tag}')
    if target is None:
        atom('POST', 'releases', dict(metadata, tag_name=tag, target_commitish='main', release_status='pre'))
        target = atom('GET', f'releases/tags/{tag}')
    assets = {a['name']: a.get('digest') for a in target.get('assets', [])}
    for name in names:
        if name in assets:
            if assets[name] != digests[name]:
                raise SystemExit(f'Conflicting AtomGit asset: {name}')
            continue
        if not target.get('prerelease'):
            raise SystemExit('Refusing to change an incomplete published release')
        file = directory / name
        subprocess.run(['gh', 'release', 'download', tag, '-R', REPO, '-p', name, '-D', str(directory)], check=True)
        with file.open('rb') as stream:
            if 'sha256:' + hashlib.file_digest(stream, 'sha256').hexdigest() != digests[name]:
                raise SystemExit(f'Digest mismatch: {name}')
        upload(tag, file)
    target = atom('GET', f'releases/tags/{tag}')
    uploaded = {a['name']: a.get('digest') for a in target['assets']}
    if any(uploaded.get(name) != digests[name] for name in names):
        raise SystemExit('Incomplete AtomGit upload. Retry the sync.')
    if target['prerelease']:
        latest_tag = subprocess.check_output(['gh', 'api', f'repos/{REPO}/releases/latest', '--jq', '.tag_name'], text=True).strip()
        if latest_tag != tag:
            raise SystemExit('GitHub latest changed during upload')
        atom('PATCH', f'releases/{tag}', dict(metadata, release_status='latest'))
    latest = atom('GET', 'releases/latest?type=latest')
    if latest['tag_name'] != tag or latest['prerelease']:
        raise SystemExit('Unexpected latest release')
    print(f'{tag}: verified {len(names)} assets on AtomGit')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('tag')
    args = parser.parse_args()
    if not re.fullmatch(r'v[0-9]+\.[0-9]+\.[0-9]+', args.tag) or not os.environ.get('ATOMGIT_TOKEN'):
        parser.error('Provide a stable vX.Y.Z tag and set ATOMGIT_TOKEN')
    with tempfile.TemporaryDirectory() as folder:
        sync(args.tag, Path(folder))
