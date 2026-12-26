import subprocess as s,glob,os,re
r=lambda c,**k: s.run(c,shell=True,capture_output=True,text=True,**k)
r('git clone -q https://github.com/MobileGL-Dev/MobileGlues /tmp/mg && cd /tmp/mg && git checkout -q f0fb4d32794a130f4021342605a751ef2d0f84d8 && git submodule update -q --init --recursive --depth 1')
os.chdir('/tmp/mg')
C='src/main/cpp'
os.makedirs('/tmp/stub/android',exist_ok=True); open('/tmp/stub/android/log.h','w').write('#pragma once\nextern "C" int __android_log_print(int,const char*,const char*,...); extern "C" int __android_log_vprint(int,const char*,const char*,__builtin_va_list);\nenum{ANDROID_LOG_VERBOSE=2,ANDROID_LOG_DEBUG,ANDROID_LOG_INFO,ANDROID_LOG_WARN,ANDROID_LOG_ERROR,ANDROID_LOG_FATAL};\n')
def check():
    n={}
    inc=' '.join('-I'+d for d in [C,C+'/include',C+'/3rdparty',*glob.glob(C+'/3rdparty/*/include'),*glob.glob(C+'/3rdparty/*')] if os.path.isdir(d))
    from concurrent.futures import ThreadPoolExecutor as T
    fs=[f for f in glob.glob(C+'/**/*.cpp',recursive=True) if '3rdparty' not in f and 'mg.h' in open(f,errors='ignore').read()+' '+('mg.h' if '/gl/' in f else '')]
    for f,x in zip(fs,T(4).map(lambda f: r(f'clang++ -std=c++20 -I/tmp/stub -fsyntax-only -w {inc} {f}'),fs)): n[f]=[l for l in x.stderr.splitlines() if 'error:' in l]
    return n
a=check()
for p in sorted(glob.glob(os.environ['GITHUB_WORKSPACE']+'/.github/mgp/*.patch')):
    x=r('git apply '+p); print('patch',os.path.basename(p),x.returncode,x.stderr[:200])
b=check()
print('files',len(b),'clean before',sum(not v for v in a.values()),'clean after',sum(not v for v in b.values()))
for f in b:
    if len(b[f])>len(a[f]) or f.endswith(('/buffer.cpp','/gl_native.cpp')): print(f,'before',len(a[f]),'after',len(b[f])); print('\n'.join(b[f][:6]))
