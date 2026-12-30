#!/usr/bin/env python3
"""Merge per-(release, arch) build artifacts into per-release bundle dirs.

Usage: merge-bundles.py <artifacts-dir> <out-dir> <repo-root>
Artifacts layout: <artifacts-dir>/ipk-<release>-<arch>/{*.ipk,deps/*.ipk}
Output: <out-dir>/tr069-<release>/{all/*.ipk,<arch>/tr069-client_*.ipk,<arch>/deps/*.ipk,...}
"""
import glob, os, shutil, subprocess, sys, tarfile, io, re

art_root, out_root, repo = sys.argv[1:4]

def arch_of(ipk):
    try:
        with tarfile.open(ipk, 'r:*') as t:
            nm = [n for n in t.getnames() if n.endswith('control.tar.gz')][0]
            data = t.extractfile(nm).read()
        with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as c:
            nm = [n for n in c.getnames() if n.endswith('control')][0]
            txt = c.extractfile(nm).read().decode('utf-8', 'replace')
        m = re.search(r'^Architecture:\s*(\S+)', txt, re.M)
        return m.group(1) if m else 'unknown'
    except Exception:
        return 'unknown'

def mm(rel):
    parts = rel.split('.')
    return '.'.join(parts[:2]) if len(parts) >= 2 else rel

bundles = {}
for adir in sorted(glob.glob(os.path.join(art_root, 'ipk-*'))):
    name = os.path.basename(adir)[len('ipk-'):]
    # ipk-<release>-<arch> where release has dots and arch may have underscores/dashes
    # split on the first '-' only (arch names contain no '-': they use underscores)
    if '-' not in name:
        continue
    rel, arch = name.split('-', 1)
    b = bundles.setdefault(rel, {'all': {}, 'arch': {}})
    for ipk in glob.glob(os.path.join(adir, '*.ipk')):
        base = os.path.basename(ipk)
        a = arch_of(ipk)
        if a == 'all' or base.startswith(('tr069-datamodel_', 'luci-app-tr069_', 'luci-i18n-tr069-')):
            b['all'][base] = ipk
        elif base.startswith('tr069-client_'):
            b['arch'].setdefault(arch, {})[base] = ipk
    deps = os.path.join(adir, 'deps')
    if os.path.isdir(deps) and os.listdir(deps):
        b['arch'].setdefault(arch, {})
        b.setdefault('deps', {}).setdefault(arch, {})
        for ipk in glob.glob(os.path.join(deps, '*.ipk')):
            b['deps'][arch][os.path.basename(ipk)] = ipk

os.makedirs(out_root, exist_ok=True)
for rel, b in sorted(bundles.items()):
    if not b['arch']:
        print(f'warning: no arch client packages for {rel}', file=sys.stderr)
        continue
    dest = os.path.join(out_root, f'tr069-{rel}')
    if os.path.exists(dest):
        shutil.rmtree(dest)
    os.makedirs(os.path.join(dest, 'all'))
    for base, src in b['all'].items():
        shutil.copy2(src, os.path.join(dest, 'all', base))
    for arch, files in b['arch'].items():
        ad = os.path.join(dest, arch)
        os.makedirs(ad, exist_ok=True)
        for base, src in files.items():
            shutil.copy2(src, os.path.join(ad, base))
        if 'deps' in b and arch in b['deps']:
            dd = os.path.join(ad, 'deps')
            os.makedirs(dd, exist_ok=True)
            for base, src in b['deps'][arch].items():
                shutil.copy2(src, os.path.join(dd, base))
    shutil.copy2(os.path.join(repo, 'scripts/install-tr069.sh'), os.path.join(dest, 'install-tr069.sh'))
    os.chmod(os.path.join(dest, 'install-tr069.sh'), 0o755)
    open(os.path.join(dest, 'BUNDLE_RELEASE'), 'w').write(mm(rel) + '\n')
    # checksums
    h = []
    for root, dirs, files in os.walk(dest):
        for fn in sorted(files):
            if fn == 'sha256sums.txt':
                continue
            p = os.path.join(root, fn)
            relp = './' + os.path.relpath(p, dest)
            data = open(p, 'rb').read()
            import hashlib
            h.append((hashlib.sha256(data).hexdigest(), relp))
    h.sort(key=lambda x: x[1])
    with open(os.path.join(dest, 'sha256sums.txt'), 'w') as f:
        for dig, p in h:
            f.write(f'{dig}  {p}\n')
    # archive
    subprocess.run(['tar', '-C', out_root, '-czf', os.path.join(out_root, f'tr069-{rel}.tar.gz'), f'tr069-{rel}'], check=True)
    print(f'built bundle tr069-{rel} ({len(b["all"])} all, {len(b["arch"])} arch)')
