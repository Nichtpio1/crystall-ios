"""Before the website goes online: every script and style gets its content's number in its address (fps.js?v=1a2b3c4d).
A browser keeps files for ten minutes, and would otherwise run an old script in a new page."""
import hashlib, pathlib, re, sys

site = pathlib.Path(sys.argv[1])
count = 0
for page in site.glob('*.html'):
    def fresh(m):
        global count
        file = site / m[2]
        if not file.is_file():
            sys.exit(f'{page.name} wants {m[2]}, which is missing')
        count += 1
        return f'{m[1]}="{m[2]}?v={hashlib.sha256(file.read_bytes()).hexdigest()[:8]}"'
    text = page.read_bytes().decode('utf-8')
    page.write_bytes(re.sub(r'\b(src|href)="([\w./-]+\.(?:js|css))"', fresh, text).encode('utf-8'))
print(count, 'addresses')
if not count:
    sys.exit('nothing found')
