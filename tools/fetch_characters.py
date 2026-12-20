#!/usr/bin/env python3
"""下载第五人格全部角色 3D 模型（87 个）到 3DViewerIDV 的 wwwroot。

规则与 3DViewerIDV 官方 `CharacterDownloadService` 完全一致：
  - 目录：<wwwroot>/<hunters|survivors>/<cleanName>/ ，文件名 <cleanName>.gltf
  - cleanName = zy.Trim('"', '\'', '“', '”', '‘', '’')
  - 若响应是 GLB（魔数 "glTF"）直接写字节；否则按 JSON 解析
  - 拉取 buffers / images 中非 data: 的 uri，放到同目录（同名相对路径）

用法：
  python tools/fetch_characters.py                # 下载全部
  python tools/fetch_characters.py --workers 10 --force
  python tools/fetch_characters.py --only 厂长 --type hunters
"""
import argparse
import concurrent.futures as cf
import json
import os
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

DEFAULT_CATALOG = Path(os.environ.get("APPDATA", "")) / "neo-bpsys-wpf/Plugins/3DViewerIDV/characters_catalog.json"
DEFAULT_OUT = Path(os.environ.get("APPDATA", "")) / "neo-bpsys-wpf/Plugins/3DViewerIDV/wwwroot"

QUOTES = '"\'\u201c\u201d\u2018\u2019'
UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) 3DBP-fetch/1.0"
PROXY = urllib.request.getproxies()

_opener = urllib.request.build_opener(urllib.request.ProxyHandler(PROXY))


def clean_name(zy: str) -> str:
    return zy.strip(QUOTES)


def fetch_bytes(url: str, tries: int = 3, timeout: int = 60) -> bytes:
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with _opener.open(req, timeout=timeout) as r:
                return r.read()
        except Exception as e:  # noqa: BLE001
            last = e
            time.sleep(1.5 * (i + 1))
    raise RuntimeError(f"GET {url} failed: {last}")


def safe_rel(uri: str) -> str:
    """把 gltf 里的相对 uri 变成安全的相对路径。"""
    p = urllib.parse.unquote(uri).replace("\\", "/").lstrip("/")
    parts = [x for x in p.split("/") if x and x != "."]
    if ".." in parts:
        parts = [x for x in parts if x != ".."]
    return "/".join(parts)


def download_one(type_dir: str, entry: dict, out_root: Path, force: bool) -> dict:
    zy = entry.get("zy", "")
    url = entry.get("modelUrl", "")
    name = clean_name(zy)
    d = out_root / type_dir / name
    model_path = d / f"{name}.gltf"
    res = {"type": type_dir, "zy": zy, "name": name, "ok": False, "glb": False, "files": 0, "bytes": 0, "error": ""}
    try:
        d.mkdir(parents=True, exist_ok=True)
        if model_path.exists() and model_path.stat().st_size > 0 and not force:
            # 已存在：检查引用是否齐全
            ok = True
            head = model_path.read_bytes()[:4]
            if head == b"glTF":
                res["glb"] = True
            else:
                try:
                    doc = json.loads(model_path.read_text(encoding="utf-8"))
                    for b in doc.get("buffers", []):
                        u = b.get("uri", "")
                        if u and not u.startswith("data:"):
                            if not (d / safe_rel(u)).exists():
                                ok = False
                    for im in doc.get("images", []):
                        u = im.get("uri", "")
                        if u and not u.startswith("data:"):
                            if not (d / safe_rel(u)).exists():
                                ok = False
                except Exception:
                    ok = False
            if ok:
                res.update(ok=True, files=sum(1 for _ in d.iterdir()),
                           bytes=sum(f.stat().st_size for f in d.iterdir() if f.is_file()))
                res["skipped"] = True
                return res

        raw = fetch_bytes(url)
        if raw[:4] == b"glTF":
            model_path.write_bytes(raw)
            res["glb"] = True
            res["files"] = 1
            res["bytes"] = len(raw)
            res["ok"] = True
            return res

        text = raw.decode("utf-8", errors="replace")
        model_path.write_text(text, encoding="utf-8")
        doc = json.loads(text)
        base = url[: url.rfind("/") + 1]
        todo = []
        for b in doc.get("buffers", []):
            u = b.get("uri", "")
            if u and not u.startswith("data:"):
                todo.append(u)
        for im in doc.get("images", []):
            u = im.get("uri", "")
            if u and not u.startswith("data:"):
                todo.append(u)
        seen = set()
        for u in todo:
            rel = safe_rel(u)
            if not rel or rel in seen:
                continue
            seen.add(rel)
            dst = d / rel
            if dst.exists() and dst.stat().st_size > 0 and not force:
                continue
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(fetch_bytes(base + urllib.parse.quote(u, safe="/:?=&%._-")))
        files = [f for f in d.rglob("*") if f.is_file()]
        res.update(ok=True, files=len(files), bytes=sum(f.stat().st_size for f in files))
        return res
    except Exception as e:  # noqa: BLE001
        res["error"] = str(e)[:300]
        return res


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--catalog", default=str(DEFAULT_CATALOG))
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--only", default="")
    ap.add_argument("--type", default="")
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()

    catalog = json.loads(Path(args.catalog).read_text(encoding="utf-8"))
    out_root = Path(args.out)
    tasks = []
    for type_dir, key in (("hunters", "hunters"), ("survivors", "survivors")):
        if args.type and args.type != type_dir:
            continue
        for e in catalog.get(key, []):
            if args.only and args.only not in e.get("zy", "") and args.only != e.get("name", ""):
                continue
            tasks.append((type_dir, e))

    print(f"[fetch] {len(tasks)} 个模型 -> {out_root}  workers={args.workers}", flush=True)
    t0 = time.time()
    results = []
    done = 0
    with cf.ThreadPoolExecutor(max_workers=args.workers) as ex:
        futs = {ex.submit(download_one, td, e, out_root, args.force): (td, e) for td, e in tasks}
        for fut in cf.as_completed(futs):
            r = fut.result()
            results.append(r)
            done += 1
            tag = "OK " if r["ok"] else "ERR"
            extra = "glb " if r["glb"] else ""
            print(f"[{done:02d}/{len(tasks)}] {tag} {r['type']}/{r['name']} {extra}"
                  f"{r['files']}f {r['bytes']/1024/1024:.1f}MB"
                  + (f"  {r['error']}" if r["error"] else "")
                  + (" (skip)" if r.get("skipped") else ""), flush=True)

    ok = [r for r in results if r["ok"]]
    bad = [r for r in results if not r["ok"]]
    total_bytes = sum(r["bytes"] for r in ok)
    print(f"\n[fetch] done in {time.time()-t0:.0f}s: ok={len(ok)}/{len(results)} "
          f"total={total_bytes/1024/1024:.1f}MB failed={len(bad)}", flush=True)
    for r in bad:
        print("  FAIL", r["type"], r["name"], r["error"], flush=True)

    report = out_root / "_3dbp_fetch_report.json"
    report.write_text(json.dumps({
        "when": time.strftime("%Y-%m-%d %H:%M:%S"),
        "total": len(results), "ok": len(ok), "failed": len(bad),
        "bytes": total_bytes, "items": sorted(results, key=lambda x: (x["type"], x["zy"])),
    }, ensure_ascii=False, indent=1), encoding="utf-8")
    print("[fetch] report ->", report)
    return 0 if not bad else 2


if __name__ == "__main__":
    sys.exit(main())
