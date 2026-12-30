#!/usr/bin/env python3
"""Discover official OpenWrt SDK URLs for every package architecture of a release.

Queries downloads.openwrt.org target/subtarget pages + profiles.json (arch_packages)
and emits a JSON array suitable for a GitHub Actions matrix:
  [{"release": "23.05.6", "arch": "mipsel_24kc", "target": "ramips/mt7621",
    "sdk_url": "https://.../openwrt-sdk-...tar.xz", "feeds_branch": "openwrt-23.05"}]
"""
import concurrent.futures, json, re, sys, urllib.request

BASE = "https://downloads.openwrt.org/releases"
UA = {"User-Agent": "openwrt-tr069-sdk-discovery/1.0"}

def fetch(url, timeout=30):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read().decode("utf-8", "replace")

def links(html):
    return sorted(set(x for x in re.findall(r'href="([^"]+)/"', html)
                      if "/" not in x.rstrip("/") and not x.startswith(("http", "?"))))

def latest_releases():
    html = fetch(BASE + "/")
    vers = {}
    for v in re.findall(r'href="((?:21\.02|22\.03|23\.05|24\.10)\.[0-9]+)/"', html):
        branch = ".".join(v.split(".")[:2])
        key = tuple(int(x) for x in v.split("."))
        if branch not in vers or key > tuple(int(x) for x in vers[branch].split(".")):
            vers[branch] = v
    return dict(sorted(vers.items()))

def discover_release(rel):
    targets_html = fetch(f"{BASE}/{rel}/targets/")
    targets = [t for t in links(targets_html) if not t.startswith(".")]
    jobs = []
    def inspect_target(target):
        out = []
        try:
            sub_html = fetch(f"{BASE}/{rel}/targets/{target}/")
        except Exception:
            return out
        for sub in links(sub_html):
            if sub.startswith(".") or sub in ("packages",):
                continue
            try:
                prof = json.loads(fetch(f"{BASE}/{rel}/targets/{target}/{sub}/profiles.json"))
                arch = prof.get("arch_packages")
            except Exception:
                continue
            if not arch:
                continue
            try:
                subdir_html = fetch(f"{BASE}/{rel}/targets/{target}/{sub}/")
            except Exception:
                continue
            sdks = sorted(set(re.findall(r'(openwrt-sdk-[^"<> ]*Linux-x86_64\.tar\.(?:xz|zst|gz))', subdir_html)))
            if not sdks:
                continue
            sdk = next((s for s in sdks if "_musl" in s), sdks[0])
            out.append({
                "release": rel,
                "arch": arch,
                "target": f"{target}/{sub}",
                "sdk_url": f"{BASE}/{rel}/targets/{target}/{sub}/{sdk}",
                "feeds_branch": "openwrt-" + ".".join(rel.split(".")[:2]),
            })
        return out
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        for res in ex.map(inspect_target, targets):
            jobs.extend(res)
    # one SDK per architecture (prefer a target with musl + stable name)
    by_arch = {}
    for j in sorted(jobs, key=lambda x: (x["target"])):
        by_arch.setdefault(j["arch"], j)
    return [by_arch[a] for a in sorted(by_arch)]

def main():
    args = sys.argv[1:]
    rels = []
    if args:
        for a in args:
            if a in ("21.02", "22.03", "23.05", "24.10"):
                rels.append(latest_releases()[a])
            else:
                rels.append(a)
    else:
        rels = list(latest_releases().values())
    result = []
    for rel in rels:
        result.extend(discover_release(rel))
    print(json.dumps(result, indent=2))

if __name__ == "__main__":
    main()
