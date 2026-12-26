#!/usr/bin/env python3
"""How often Crystall was downloaded, for the website: writes <folder>/downloads.json.

GitHub counts for each file. The apps for Windows and Mac are one file each that each version replaces, and the count starts again
then: what the files before it had is carried on from the downloads.json that is online now.
"""
import json, os, sys, time, urllib.error, urllib.request

REPO, SITE = os.environ.get('GITHUB_REPOSITORY', 'Nichtpio1/crystall-ios'), 'https://nichtpio1.github.io/crystall-ios/downloads.json'

def get(url, token=None):
    for left in (2, 1, 0):
        try:
            request = urllib.request.Request(url, headers={'User-Agent': 'crystall-website', **({'Authorization': 'Bearer ' + token} if token else {})})
            with urllib.request.urlopen(request, timeout=30) as answer:
                return json.load(answer)
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            if not left: raise
        except (OSError, ValueError):
            if not left: raise  # better no new page than one that forgot the count
        time.sleep(5)

def one(name, names, assets, old):
    """All downloads of an app whose file each version replaces."""
    files = [a for a in assets if a['name'] in names]
    earlier, last, seen = old.get(name + 'Earlier', 0), old.get(name + 'File'), old.get(name + 'Seen', 0)
    if files:
        now = max(files, key=lambda f: f['id'])
        if last is not None and last != now['id']: earlier, seen = earlier + seen, 0
        last, seen = now['id'], max(seen, now['download_count'])
    return {name: earlier + seen, name + 'Earlier': earlier, name + 'File': last, name + 'Seen': seen}

def count(releases, before, android=()):
    assets, old = [a for r in releases for a in r['assets']], before or {}
    ios = sum(a['download_count'] for a in assets if a['name'].endswith('.ipa'))
    # A deleted old version does not take its downloads with it
    apk = sum(a['download_count'] for r in android for a in r['assets'] if a['name'].endswith('.apk'))
    return {'ios': max(ios, old.get('ios', 0)), 'android': max(apk, old.get('android', 0)), **one('windows', ('Crystall-Setup.exe', 'Crystall-Windows.exe'), assets, old), **one('mac', ('Crystall-Mac.dmg',), assets, old),
            **one('linux', ('Crystall-x86_64.AppImage',), assets, old), **one('linuxArm', ('Crystall-aarch64.AppImage',), assets, old)}

def test():
    def releases(ipa, id, n): return [{'assets': [{'name': 'Crystall.ipa', 'id': 1, 'download_count': ipa}, {'name': 'Crystall-with-Java.ipa', 'id': 2, 'download_count': 5}]},
                                      {'assets': [{'name': 'Crystall-Windows.exe', 'id': id, 'download_count': n}]}]
    a = count(releases(10, 7, 6), None); assert (a['ios'], a['windows']) == (15, 6)
    b = count(releases(12, 7, 9), a); assert (b['ios'], b['windows']) == (17, 9)
    c = count(releases(12, 8, 0), b); assert c['windows'] == 9
    d = count(releases(12, 8, 4), c); assert d['windows'] == 13
    e = count(releases(12, 9, 1), d); assert e['windows'] == 14
    assert count([], e)['windows'] == 14
    f = count(releases(12, 9, 1) + [{'assets': [{'name': 'Crystall-Setup.exe', 'id': 10, 'download_count': 2}]}], e); assert f['windows'] == 16
    assert f['mac'] == 0
    mac = lambda id, n: [{'assets': [{'name': 'Crystall-Mac.dmg', 'id': id, 'download_count': n}, {'name': 'Crystall-Mac.zip', 'id': id + 1, 'download_count': 50}]}]
    g = count(mac(20, 3), f); h = count(mac(30, 2), g); assert (g['mac'], h['mac'], h['windows']) == (3, 5, 16)
    apk = [{'assets': [{'name': 'Crystall-1.0b4-arm64-v8a.apk', 'id': 5, 'download_count': 4}, {'name': 'x.txt', 'id': 6, 'download_count': 9}]}]
    i = count([], h, apk); assert (i['android'], count([], i)['android'], i['mac']) == (4, 4, 5)
    lin = lambda id, n: [{'assets': [{'name': 'Crystall-x86_64.AppImage', 'id': id, 'download_count': n}, {'name': 'Crystall-aarch64.AppImage', 'id': id + 1, 'download_count': 1}]}]
    j = count(lin(40, 2), i); k = count(lin(50, 3), j); assert (k['linux'], k['linuxArm'], k['mac']) == (5, 2, 5)
    print('downloads.py: fine')

if sys.argv[1] == 'test':
    test()
else:
    token, releases, page = os.environ.get('GH_TOKEN'), [], 1
    while True:
        part = get(f'https://api.github.com/repos/{REPO}/releases?per_page=100&page={page}', token)
        releases += part
        if len(part) < 100: break
        page += 1
    android = get('https://api.github.com/repos/Nichtpio1/Crystall-android/releases?per_page=100', token) or []
    result = count(releases, get(SITE + '?' + str(int(time.time()))), android)
    with open(os.path.join(sys.argv[1], 'downloads.json'), 'w') as f: json.dump(result, f)
    print(result)
