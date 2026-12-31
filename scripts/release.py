"""Validate one universal build and prepare its GitHub Release assets."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo",default="leota101/ParallelPDF")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9-]+/[A-Za-z0-9_.-]+",args.repo):
        parser.error("expected owner/repository")
    base = "https://github.com/"+args.repo+"/releases/"
    reference = json.loads((ROOT/"plugin/manifest.json").read_text(encoding="utf8"))
    v = reference["version"]
    if not re.fullmatch(r"\d+\.\d+\.\d+",v):
        raise ValueError("Expected a numeric release version")
    xpi = ROOT/"build"/f"ParallelPDF-{v}.xpi"
    with ZipFile(xpi) as z:
        required = ["bootstrap.js","engine.b64","LICENSE","PRIVACY.md","THIRD_PARTY_NOTICES.md",
                    "win/python.exe","win/python314.dll","win/pypdfium2_raw/pdfium.dll","win/ParallelSC.ttf",
                    "win/parallel.py","win/geometry.py","win/compose.py","win/ocr.py","win/packages.zip",
                    "win/LICENSE.txt","notices/NotoSansSC-OFL.txt","preferences.xhtml","preferences.js"]
        if z.testzip() is not None or not all(f in z.namelist() for f in required):
            raise ValueError("Incomplete universal XPI")
        manifest = json.loads(z.read("manifest.json"))
        app = manifest["applications"]["zotero"]
        if manifest["version"]!=v or app["id"]!=reference["applications"]["zotero"]["id"]:
            raise ValueError("ID/version mismatch")
        if app["update_url"]!=base+"latest/download/updates.json":
            raise ValueError("Wrong GitHub repository in the XPI. Rebuild with --repo.")
        for path in z.namelist():
            if path.lower().endswith((".pdf",".sqlite",".env",".log",".ds_store")):
                raise ValueError("Unexpected file: "+path)
    target = ROOT/"dist"
    target.mkdir(exist_ok=True)
    if any(f.name!=xpi.name for f in target.glob("ParallelPDF-*.xpi")):
        raise ValueError("Move old release files out of dist first")
    shutil.copyfile(xpi,target/xpi.name)
    digest = lambda f: hashlib.sha256(f.read_bytes()).hexdigest()
    entry = dict(version=v,update_link=base+f"download/v{v}/{xpi.name}",update_hash="sha256:"+digest(xpi),
                 applications={"zotero":{key:app[key] for key in ["strict_min_version","strict_max_version"]}})
    updates = {"addons":{app["id"]:{"updates":[entry]}}}
    u = target/"updates.json"
    u.write_text(json.dumps(updates,indent=2)+"\n",encoding="utf8",newline="\n")
    (target/"SHA256SUMS.txt").write_text("".join(f"{digest(f)}  {f.name}\n" for f in [xpi,u]),encoding="ascii",newline="\n")
    print(f"v{v}: {xpi.name} / updates.json / SHA256SUMS.txt")


if __name__=="__main__":
    main()
