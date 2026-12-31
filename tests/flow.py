import subprocess, json, re, ctypes, unicodedata, zipfile, base64, sys
from pathlib import Path
from pypdfium2 import PdfDocument, raw
version=json.loads(Path("plugin/manifest.json").read_text())["version"]
exe=Path('build/flow-test')
exe.write_bytes(base64.b64decode(zipfile.ZipFile(f'build/ParallelPDF-{version}.xpi').read('engine.b64')))
exe.chmod(0o700)
def render(mode, corrupt=False):
    out=f'build/flow-proof-{mode}.pdf'
    p=subprocess.Popen([str(exe),'build/break.pdf',out,mode],stdin=-1,stdout=-1,text=True,stderr=-3)
    seen=0
    for line in p.stdout:
        r=json.loads(line)
        if 'texts' not in r: break
        vs=[]
        for t in r['texts']:
            if 'With a more' in t:
                assert "With a more perpendicular orientation of the PDI core," in t
                assert t.endswith("influences the interfacial dipole.")
                seen+=1
            assert "Published online" not in t
            assert not t.startswith("perpendicular")
            if 'flow rate' in t: assert "100 ml min^{−1}" in r["symbols"].values(),r["symbols"]
            if 'isolated peak' in t: assert "1,033 cm^{−1}" in r["symbols"].values(),r["symbols"]
            ms=re.findall(r"\[\[M\d+\]\]",t)
            def fill(s): return s.format(*ms)
            if t=='Material characterization.': v='材料表征'
            elif t.startswith('[[M') and 'NMR' in t:
                assert [r["symbols"][m] for m in ms]==["^{1}H","^{13}C","400 MHz","1,033 cm^{−1}"]
                v=fill('在室温下用布鲁克 AVANCE {2} 波谱仪测定{0} NMR 和{1} NMR 谱。在样品光谱的 {3} 处观察到一个峰。')
                if corrupt:v=v.replace(ms[0],"")
            elif t=='DFT calculation.': v='DFT 计算'
            elif t.startswith('The molecular'):v='使用 Gaussian 软件和 B3LYP 泛函进行分子密度泛函理论计算。'
            elif t=='SFG measurement.': v='SFG 测量'
            elif t.startswith('The measurements'): v=fill('对完整器件进行了测量。溶液（{}）中的流量保持在 {}。'.format(ms[1],ms[0]))
            elif t.startswith('As is well known'):v='众所周知，界面层分子的堆积方式从根本上影响活性层的表面性质。当 PDI 核取向更趋垂直时，我们希望了解这种取向如何影响界面偶极。'
            elif t.startswith('An isolated'): v=fill('在 {} 处观察到孤立峰。')
            elif t=='Charge response.':v='电荷响应'
            elif t.startswith('The surface'):v='在室温下测定表面能。'
            elif t.startswith('The original'):v=fill('文中原式以 {} 表示。')
            else: raise Exception(t)
            vs.append(v)
        print(json.dumps(vs),file=p.stdin,flush=True)
    assert p.wait()==0 and r["joined"]==1 and r["protected"]==int(corrupt) and r["tight"]==0 and seen==1,r
    print(mode,r,flush=True)
    doc=PdfDocument(out)
    for n,pg in enumerate(doc):
        width=pg.get_size()[0]/2
        text=pg.get_textpage()
        s=unicodedata.normalize('NFKC',text.get_text_bounded(left=width))
        if not corrupt:
            pg.render(scale=2).to_pil().save(f'build/flow-test-{n}.png')
            print(n,s.replace('\r\n',' ')[:260])
            if n==0:
                assert '在线发表' in s and '2026年6月19日' in s
                assert '众所周知' in s
            else:assert '界面偶极' in s
            for i in range(text.count_chars()):
                ch=unicodedata.normalize("NFKC",chr(raw.FPDFText_GetUnicode(text,i)))
                if text.get_charbox(i)[0]<width or ch not in '材算电完温观活':continue
                buf=ctypes.create_string_buffer(256)
                raw.FPDFText_GetFontInfo(text,i,buf,len(buf),None)
                font=buf.value.decode()
                if ch=='材' or (ch=='电' and n==1 and text.get_charbox(i)[1]<310):assert 'Semibold' in font,(ch,font)
                if ch in '完温观活':assert 'Regular' in font,(ch,font)
render("0")
render("1")
render("0",True)
