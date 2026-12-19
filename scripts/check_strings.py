# Checks that every line of a Localizable.strings file is "key" = "value"; (iOS drops the whole file otherwise)
import re,sys
total=0
for p in sys.argv[1:]:
    s=open(p,encoding='utf-8').read()
    s2=re.sub(r'/\*.*?\*/','',s,flags=re.S)
    bad=0
    for n,line in enumerate(s2.split('\n'),1):
        t=line.strip()
        if not t or t.startswith('//'): continue
        if not re.fullmatch(r'"(?:[^"\\]|\\.)*"\s*=\s*"(?:[^"\\]|\\.)*"\s*;',t):
            bad+=1; print(p,n,t[:120])
    total+=bad
sys.exit(1 if total else 0)
