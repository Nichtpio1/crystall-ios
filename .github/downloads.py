#!/usr/bin/env python3
"""How often Crystall was downloaded, for the website: writes <folder>/downloads.json.

GitHub counts for each file. The Windows app is one file that each version replaces, and its count starts again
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

def count(releases, before):
    ios, files = 0, []
    for release in releases:
        for asset in release['assets']:
            if asset['name'].endswith('.ipa'): ios += asset['download_count']
            if asset['name'] in ('Crystall-Setup.exe', 'Crystall-Windows.exe'): files.append(asset)
    old = before or {}
    earlier, last, seen = old.get('windowsEarlier', 0), old.get('windowsFile'), old.get('windowsSeen', 0)
    if not files:
        return {'ios': max(ios, old.get('ios', 0)), 'windows': earlier + seen, 'windowsEarlier': earlier, 'windowsFile': last, 'windowsSeen': seen}
    now = max(files, key=lambda f: f['id'])
    if last is not None and last != now['id']: earlier, seen = earlier + seen, 0
    seen = max(seen, now['download_count'])
    # A deleted old version does not take its downloads with it
    return {'ios': max(ios, old.get('ios', 0)), 'windows': earlier + seen, 'windowsEarlier': earlier, 'windowsFile': now['id'], 'windowsSeen': seen}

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
    result = count(releases, get(SITE + '?' + str(int(time.time()))))
    with open(os.path.join(sys.argv[1], 'downloads.json'), 'w') as f: json.dump(result, f)
    print(result)
