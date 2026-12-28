#!/usr/bin/env python3
"""What is new in each version, for the website: writes <folder>/news.json from the releases on GitHub."""
import json, os, re, sys, urllib.request

def releases(repo):
    token, page = os.environ.get('GH_TOKEN'), 1
    while True:
        request = urllib.request.Request(f'https://api.github.com/repos/{repo}/releases?per_page=100&page={page}', headers={'User-Agent': 'crystall-website', **({'Authorization': 'Bearer ' + token} if token else {})})
        with urllib.request.urlopen(request, timeout=30) as answer: part = json.load(answer)
        yield from part
        if len(part) < 100: return
        page += 1

def news(all):
    """[(app, releases)] -> newest first. Only the versions of the apps for phones; the others keep one release that changes."""
    out = [{'app': app, 'version': r['tag_name'][1:], 'date': r['published_at'][:10], 'notes': r['body'].replace('\r\n', '\n').strip(), '_': r['published_at']}
           for app, some in all for r in some if re.fullmatch(r'v\d+\.\d+(?:\.\d+)?(?:b\d+)?', r['tag_name']) and not r.get('draft') and r.get('body')]
    out.sort(key=lambda r: r.pop('_'), reverse=True)
    return out

if __name__ == '__main__':
    if sys.argv[1] == 'test':
        r = lambda tag, at, body='x', **more: {'tag_name': tag, 'published_at': at, 'body': body, **more}
        n = news([('ios', [r('v1.0b2', '2026-12-02T10:00:00Z', ' a\r\nb\n'), r('windows', '2026-12-09T10:00:00Z'), r('v1.0b1', '2026-12-01T10:00:00Z'), r('v1.0b3', '2026-12-04T10:00:00Z', draft=True)]), ('android', [r('v1.0b1', '2026-12-02T09:00:00Z')])])
        assert [(x['app'], x['version']) for x in n] == [('ios', '1.0b2'), ('android', '1.0b1'), ('ios', '1.0b1')] and n[0] == {'app': 'ios', 'version': '1.0b2', 'date': '2026-12-02', 'notes': 'a\nb'}
        print('notes.py: fine')
    else:
        with open(sys.argv[1] + '/news.json', 'w', encoding='utf-8') as f: json.dump(news([('ios', releases('Nichtpio1/crystall-ios')), ('android', releases('Nichtpio1/Crystall-android'))]), f, ensure_ascii=False, separators=(',', ':'))
