"""Assemble one Zotero package. No downloads occur inside the plugin."""
import argparse
import base64
import hashlib
import io
import json
from pathlib import Path
import re
import sys
import urllib.request
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED, ZIP_STORED

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
CACHE = BUILD / "cache"
LOCK = json.loads((ROOT / "scripts/deps.lock.json").read_text(encoding="utf8"))


def fetch():
    CACHE.mkdir(parents=True, exist_ok=True)
    for name, meta in LOCK.items():
        path = CACHE / name
        if not path.exists():
            print("Downloading", name, flush=True)
            with urllib.request.urlopen(meta["url"], timeout=120) as response:
                blob = response.read()
            if hashlib.sha256(blob).hexdigest() != meta["sha256"]:
                raise ValueError(f"Invalid digest: {name}")
            path.write_bytes(blob)
        if hashlib.sha256(path.read_bytes()).hexdigest() != meta["sha256"]:
            raise ValueError(f"Invalid cached dependency: {name}")


def write(z, name, data, stored=False):
    if name in z.NameToInfo or name.startswith("/") or ".." in name.split("/") or "\\" in name:
        raise ValueError(name)
    info = ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
    info.create_system = 3
    info.external_attr = (0o100755 if name == "build.sh" else 0o100644) << 16
    z.writestr(info, data, compress_type=ZIP_STORED if stored else ZIP_DEFLATED, compresslevel=None if stored else 6)


def static_font():
    # Use the pinned pure-Python wheel at build time and at runtime.
    sys.path.insert(0, str(next(CACHE.glob("fonttools-*.whl"))))
    from fontTools.ttLib import TTFont
    from fontTools.varLib.instancer import instantiateVariableFont
    font = TTFont(CACHE / "NotoSansSC.ttf", recalcTimestamp=False)
    instantiateVariableFont(font, {"wght": 400}, inplace=True)
    for table in ("GDEF", "GSUB", "GPOS", "BASE", "STAT", "DSIG"):
        if table in font:
            del font[table]
    # The renderer emits Unicode text directly and does not perform OpenType shaping.
    out = io.BytesIO()
    font.save(out)
    return out.getvalue()


def windows(z):
    fetch()
    with ZipFile(CACHE / 'python.zip') as runtime:
        for name in sorted(runtime.namelist()):
            if name.endswith('._pth'):
                write(z, "win/"+name, "python314.zip\npackages.zip\n.\n")
            else:
                write(z, "win/"+name, runtime.read(name), name.endswith(".zip"))
    libs = io.BytesIO()
    with ZipFile(libs, "w") as lib:
        for name in sorted(LOCK):
            if not name.endswith(".whl"):
                continue
            with ZipFile(CACHE / name) as whl:
                for entry in sorted(whl.namelist()):
                    if entry.endswith("/"):
                        continue
                    if ".dist-info/" in entry:
                        if "license" in entry.lower() or entry.endswith("/METADATA"):
                            write(z, "notices/"+entry, whl.read(entry))
                        continue
                    if name.startswith(("pypdf-", "fonttools-")):
                        write(lib, entry, whl.read(entry), True)
                    else:
                        write(z, "win/"+entry, whl.read(entry))
    write(z, "win/packages.zip", libs.getvalue())
    write(z, "win/ParallelSC.ttf", static_font())
    write(z, "notices/NotoSansSC-OFL.txt", (CACHE/"OFL.txt").read_bytes())
    for file in sorted((ROOT/"windows").glob("*.py")):
        write(z, "win/"+file.name, file.read_bytes())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--target", choices=["windows","mac","universal"], default="windows")
    parser.add_argument("--repo", help="Owner/Repository for a universal GitHub build")
    args = parser.parse_args()
    BUILD.mkdir(exist_ok=True)
    manifest = json.loads((ROOT/"plugin/manifest.json").read_text(encoding="utf8"))
    v = manifest["version"]
    if args.repo:
        if args.target != "universal" or not re.fullmatch(r"[A-Za-z0-9-]+/[A-Za-z0-9_.-]+",args.repo):
            parser.error("--repo requires a universal build and owner/repository")
        manifest["applications"]["zotero"]["update_url"] = f"https://github.com/{args.repo}/releases/latest/download/updates.json"
        manifest["homepage_url"] = f"https://github.com/{args.repo}"
    suffix = {"windows":"-win-x64", "mac":"-mac-arm64", "universal":""}[args.target]
    if suffix:
        systems = "Windows x64" if args.target=="windows" else "Apple 芯片 Mac"
        manifest["description"] = "英文学术 PDF 左右对照翻译，支持多种 API 和本机 OCR。适用于 "+systems+"。"
    out = BUILD / f"ParallelPDF-{v}{suffix}.xpi"
    with ZipFile(out.with_suffix(".tmp"),"w") as z:
        write(z, "manifest.json", json.dumps(manifest,ensure_ascii=False,indent=2).encode("utf8"))
        for f in sorted((ROOT/"plugin").rglob("*")):
            if f.is_file() and f.name!="manifest.json" and not f.name.startswith("."):
                write(z, f.relative_to(ROOT/"plugin").as_posix(), f.read_bytes())
        js = b"\n".join((ROOT/(name+".js")).read_bytes() for name in ("api","zotero","panel","tasks"))
        write(z, "bootstrap.js", js)
        for f in ["LICENSE","THIRD_PARTY_NOTICES.md","PRIVACY.md"]:
            if (ROOT/f).is_file():
                write(z, f, (ROOT/f).read_bytes())
        if args.target in ("mac","universal"):
            write(z,"engine.b64",base64.b64encode((BUILD/"ParallelPDF").read_bytes()))
        if args.target in ("windows","universal"):
            windows(z)
    out.with_suffix(".tmp").replace(out)
    print(out)


if __name__ == "__main__":
    main()
