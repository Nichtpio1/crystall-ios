import json,re,subprocess,urllib.request as u
get=lambda x: json.load(u.urlopen(x))
m={v['id']:v['url'] for v in get('https://piston-meta.mojang.com/mc/game/version_manifest_v2.json')['versions']}
for v in ('26.3','26.4','26.4.1'):
    open('/tmp/c.jar','wb').write(u.urlopen(get(m[v])['downloads']['client']['url']).read())
    jp=lambda c: subprocess.run(['javap','-p','-c','-constants','-cp','/tmp/c.jar',c],capture_output=True,text=True).stdout
    t=jp('com.mojang.renderpearl.backend.opengl.GlUtil'); a=t.find('selectBufferBindTarget(int);'); b=t[a:a+2600].split('\n\n')[0]
    print('==',v,'usage bit -> target:',[int(x) for x in re.findall(r'(?:sipush|bipush|// int)\s+(\d+)',b)])
    t=jp('net.minecraft.client.renderer.CloudRenderer')
    for h in re.split(r'\n\n',t):
        if 'MappableRingBuffer' in h and '"<init>"' in h: print('  cloud buffers, numbers:',re.findall(r'(?:sipush|bipush|iconst_|// int)\s*(\d+)',h)[:40])
    t=jp('com.mojang.renderpearl.api.buffers.GpuBuffer'); print('  usages:',re.findall(r'(USAGE_\w+) = (\d+)',t))
    t=jp('com.mojang.renderpearl.backend.opengl.GlBuffer$Direct'); print('  map flags:',re.findall(r'(?:sipush|bipush|iconst_|// int)\s*(\d+)',t[:t.find(' map(')])[:30])
