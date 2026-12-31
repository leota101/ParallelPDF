"""Smoke-test the actual XPI and its JSON pipe. Only synthetic PDFs are created."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from zipfile import ZipFile


def fixture(path):
    doc = bytearray(b"%PDF-1.4\n")
    offsets = []
    def add(data):
        offsets.append(len(doc))
        doc.extend(f"{len(offsets)} 0 obj\n".encode()+data+b"\nendobj\n")
    def page(n):
        add(f"""<< /Type /Page /Parent 2 0 R /MediaBox [0 0 420 500]
        /Resources << /Font << /F 3 0 R >> >> /Annots [8 0 R] /Contents {n} 0 R >>""".encode())
    def content(data):
        add(f"<< /Length {len(data)} >>\nstream\n".encode()+data+b"\nendstream")
    add(b"<< /Type /Catalog /Pages 2 0 R >>")
    add(b"<< /Type /Pages /Count 2 /Kids [4 0 R 6 0 R] >>")
    add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    page(5)
    content(b"""BT /F 14 Tf 40 455 Td (Solar cell measurements) Tj ET
BT /F 11 Tf 40 408 Td (The reported efficiency was 18.8%.) Tj /F 7 Tf 4 Ts (7) Tj ET
BT /F 10 Tf 40 292 Td (Figure 1. Sample data for testing.) Tj
0 -13 Td (\\(A\\) Current measurements under light.) Tj
0 -13 Td (\\(B\\) Voltage measurements in the dark.) Tj ET
BT /F 11 Tf 40 58 Td (As the angle increases, we observe a more) Tj ET""")
    page(7)
    content(b"""BT /F 11 Tf 40 460 Td (perpendicular orientation of the molecular layer.) Tj ET
BT /F 11 Tf 40 414 Td (The measured spectrum shows the strongest peak.) Tj ET
BT /F 14 Tf 40 342 Td (References) Tj ET
BT /F 11 Tf 40 316 Td (Untranslated bibliography entry in English.) Tj ET""")
    add(b"<< /Type /Annot /Subtype /Text /Contents (PRIVATE_NOTE) /Rect [42 104 60 122] >>")
    start = len(doc)
    doc += f"xref\n0 {len(offsets)+1}\n0000000000 65535 f \n".encode()
    for offset in offsets:
        doc += f"{offset:010d} 00000 n \n".encode()
    doc += f"trailer\n<< /Size {len(offsets)+1} /Root 1 0 R >>\nstartxref\n{start}\n%%EOF\n".encode()
    path.write_bytes(doc)


def check(xpi):
    with tempfile.TemporaryDirectory(prefix="parallel test ") as folder:
        root = Path(folder)
        with ZipFile(xpi) as package:
            assert package.testzip() is None
            for name in package.namelist():
                if name.startswith("win/"):
                    assert all(re.fullmatch("[0-9A-Za-z_!+.-]+",part) and not part.endswith(".") for part in name.split("/"))
                    package.extract(name,root)
        engine = root/"win"
        for name in ("python.exe","python314.dll","pypdfium2_raw/pdfium.dll"):
            data = (engine/name).read_bytes()
            offset = int.from_bytes(data[60:64],"little")
            assert data[:2]==b"MZ" and data[offset:offset+6]==b"PE\x00\x00\x64\x86"
        source = root/"中文 稿件 (2) & samples.pdf"
        dest = root/"试验 输出.pdf"
        fixture(source)
        original = hashlib.sha256(source.read_bytes()).hexdigest()
        if os.name == "nt":
            cmd = [str(engine/"python.exe"),"-I","-B","-u","-X","utf8"]
            script = [str(engine/"parallel.py")]
            subprocess.run(cmd+["-c","import pypdfium2,pypdf,fontTools; from winrt.windows.media.ocr import OcrEngine; from winrt.windows.graphics.imaging import SoftwareBitmap"],check=True)
        else:
            # Substitute only the host interpreter and host PDFium binary.
            import pypdfium2
            cmd = [sys.executable,"-I","-S","-B","-u","-X","utf8"]
            setup = f"import sys,runpy;sys.path[:0]=[{str(engine/'packages.zip')!r},{str(Path(pypdfium2.__file__).parent.parent)!r},{str(engine)!r}];"
            script = ["-c",setup+"runpy.run_path("+repr(str(engine/"parallel.py"))+",run_name='__main__')"]
            cmd_for_validation = cmd+["-c",setup]
        proc = subprocess.Popen(cmd+script+[str(source),str(dest),"0"],stdin=-1,stdout=-1,text=True,encoding="utf-8")
        requests = []
        try:
            for line in proc.stdout:
                data = json.loads(line)
                assert "error" not in data,data
                if "done" in data:
                    break
                requests.append(data)
                translated = []
                for t in data["texts"]:
                    tags = re.findall(r"\[\[[MC]\d+\]\]",t)
                    if "angle increases" in t:
                        v = "角度增大时，我们观察到分子层的取向更接近垂直方向。"
                    elif t.startswith("Figure"):
                        v = "图 1 实测数据。"+tags[0]+"光照电流。"+tags[1]+"暗态电压。"
                    else:
                        v = "测试结果。"+"".join(tags)
                    translated.append(v)
                proc.stdin.write(json.dumps(translated,ensure_ascii=False)+"\n")
                proc.stdin.flush()
            assert proc.wait(timeout=15)==0
        finally:
            if proc.poll() is None:
                proc.kill()
        assert len(requests)==2 and data["done"]>=4 and data["refPages"]==1,data
        assert data["joined"]==1 and data["citations"]==1 and not data["protected"],data
        sent = json.dumps(requests)
        assert "PRIVATE_NOTE" not in sent and "bibliography" not in sent
        assert "more perpendicular" in sent and "18.8%" in sent
        assert hashlib.sha256(source.read_bytes()).hexdigest()==original
        assert b"PRIVATE_NOTE" not in dest.read_bytes()
        verify = """
import pypdfium2 as p
from pypdfium2 import raw
doc = p.PdfDocument(sys.argv[1])
assert len(doc)==2
for page in doc:
    assert raw.FPDFPage_GetAnnotCount(page)==0
    assert page.get_size()==(840,500)
    t = page.get_textpage().get_text_bounded(left=420)
    assert any('\\u4e00'<=c<='\\u9fff' for c in t),t
    im = page.render(scale=.5)
    assert im.width==420
"""
        if os.name=="nt":
            cmd_for_validation=cmd+["-c","import sys;"]
        cmd_for_validation[-1]+=verify
        subprocess.run(cmd_for_validation+[str(dest)],check=True,timeout=45)
        print("Windows engine smoke test passed:",os.name,data)


if __name__=="__main__":
    check(sys.argv[1])
