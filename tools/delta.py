"""Build NSD1 patches for the three most recent published ARM64 releases."""
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import tempfile

def make_patch(source, target, output):
    from bsdiff4.core import diff
    from bsdiff4.format import unpack_control_block
    old = source.read_bytes()
    new = target.read_bytes()
    ctrl, changes, literals = diff(old, new)
    pos = di = li = 0
    with gzip.GzipFile(str(output), 'wb', compresslevel=6, mtime=0) as stream:
        stream.write(b'NSD1' + hashlib.sha256(old).digest() + struct.pack('>I', len(new)))
        for x, y, seek in unpack_control_block(ctrl):
            if x or y:
                if x and (pos < 0 or pos + x > len(old)):
                    raise ValueError('Invalid source range')
                stream.write(struct.pack('>III', pos if x else 0, x, y))
                stream.write(changes[di:di+x])
                stream.write(literals[li:li+y])
            pos += x + seek
            di += x
            li += y
    if di + li != len(new):
        raise ValueError('Incomplete delta')

def build_patches(version, apk, repo, run):
    releases = json.loads(run('gh','api',f'repos/{repo}/releases?per_page=30',read=True))
    bases = []
    for release in releases:
        tag = release['tag_name']
        match = re.fullmatch(r'v(\d+\.\d+\.\d+)\+(\d+)',tag)
        if release['draft'] or not match or int(match[2]) >= int(version.split('+')[1]):
            continue
        name = f'NeuroScale-{match[1]}-arm64-test.apk'
        for asset in release['assets']:
            if asset['name']==name and asset['state']=='uploaded':
                bases.append((int(match[2]),tag,name,asset.get('digest')))
    results = []
    with tempfile.TemporaryDirectory() as tmp:
        java = Path(os.environ['JAVA_HOME'])/'bin'
        subprocess.run([java/'javac.exe','-d',tmp,
            'android/app/src/main/java/org/neuroscale/neuroscale/Delta.java',
            'test/DeltaCheck.java'],check=True)
        for code,tag,name,digest in sorted(bases,reverse=True)[:3]:
            source = apk.parent/name
            if not source.exists() or 'sha256:'+hashlib.sha256(source.read_bytes()).hexdigest()!=digest:
                run('gh','release','download',tag,'--repo',repo,'--pattern',name,'--dir',tmp)
                source = Path(tmp)/name
            if 'sha256:'+hashlib.sha256(source.read_bytes()).hexdigest()!=digest:
                raise ValueError('Base package digest mismatch: '+tag)
            out = apk.parent/f"NeuroScale-{version.split('+')[0]}-from-{code}.nsd"
            make_patch(source,apk,out)
            subprocess.run([java/'java.exe','-cp',tmp,'DeltaCheck',source,out,apk],check=True)
            if out.stat().st_size < apk.stat().st_size:
                results.append(out)
                print(tag, 'verified', out.stat().st_size,flush=True)
    return results
