"""Run from the project root after building tests/typography.swift and using it to create build/tall.pdf."""
import re, json, subprocess, zipfile, base64, ctypes, unicodedata
from pathlib import Path
import pypdfium2 as pdf
from pypdfium2 import raw

version=json.loads(Path("plugin/manifest.json").read_text())["version"]
exe=Path('build/typography-engine')
exe.write_bytes(base64.b64decode(zipfile.ZipFile(f'build/ParallelPDF-{version}.xpi').read('engine.b64')))
exe.chmod(0o700)
translations=[
("Surface energy","表面能测量"),
("Contact angles","使用同一台仪器测量两种液体的接触角，并按以下方法确定表面能。"),
("where γsD and γsP","其中 γsD 和 γsP 分别表示固体总表面能的色散分量和极性分量。液体的表面能包含 γlD 和 γlP，两种测试液体的这些数值均已知。"),
("To solve for γsD and γsP,","为求解 γsD 和 γsP，需要测量两种不同测试液体的接触角。"),
("Finally,","最后，将色散分量和极性分量相加，得到固体的总表面能，γs = γsD + γsP。"),
("Molecular dynamics","分子动力学模拟"),
("The simulations","使用该软件包进行模拟。随后对所有模拟样品进行第二步处理。"),
("Results","测试结果")]
for mode in ['0','1']:
    out=f'build/proof-{version}-{mode}.pdf'
    proc=subprocess.Popen([str(exe),'build/tall.pdf',out,mode],stdin=-1,stdout=-1,text=True,stderr=-3)
    for line in proc.stdout:
        r=json.loads(line)
        if 'texts' not in r: break
        texts=r['texts']
        assert len(texts)==len(translations),texts
        names={tag:desc.replace("_{","").replace("^{","").replace("}","") for tag,desc in r["symbols"].items()}
        vals=[]
        for text,(prefix,zh) in zip(texts,translations):
            for tag,ascii_name in sorted(names.items(),key=lambda item:-len(item[1])):
                text=text.replace(tag,ascii_name)
                zh=zh.replace(ascii_name,tag)
            assert text.startswith(prefix),text
            vals.append(zh)
        assert not any('Springer' in x or 'rights reserved' in x.lower() or 'use apply' in x for x in texts),texts
        print(json.dumps(vals),file=proc.stdin,flush=True)
    assert proc.wait()==0 and r['total']==2 and r['tight']==0 and r['done']==16,r
    print('image switch',mode,r)
    d=pdf.PdfDocument(out)
    for page in d:
        t=page.get_textpage()
        content=''.join(unicodedata.normalize('NFKC',chr(raw.FPDFText_GetUnicode(t,i))) for i in range(t.count_chars()) if t.get_charbox(i)[0]>page.get_size()[0]/2)
        assert '表1|测试结果' in ''.join(content.split()),content[-120:]
        seen={}
        glyphs=[]
        for i in range(t.count_chars()):
            glyph=unicodedata.normalize('NFKC',chr(raw.FPDFText_GetUnicode(t,i)))
            box=t.get_charbox(i)
            if box[0]>page.get_size()[0]/2 and glyph in "γDs":glyphs.append((glyph,box))
            if not '\u4e00'<=glyph<='\u9fff': continue
            buf=ctypes.create_string_buffer(256)
            raw.FPDFText_GetFontInfo(t,i,buf,len(buf),None)
            name=buf.value.decode().split('+')[-1]
            matrix=raw.FS_MATRIX()
            assert raw.FPDFText_GetMatrix(t,i,matrix)
            size=round(raw.FPDFText_GetFontSize(t,i)*abs(matrix.d),2)
            seen.setdefault(glyph,[]).append((name,size))
        keys=dict()
        for char,box in glyphs:keys.setdefault(char,box)
        assert keys["D"][3]>keys["γ"][3]>keys["s"][3] and keys["D"][1]>keys["s"][3],keys
        assert abs(keys["D"][0]-keys["s"][0])<1 and keys["D"][0]>keys["γ"][0],keys
        allowed=set("表面能测量分子动力学模拟")
        assert all('Regular' in f or ch in allowed for ch in seen for f,sz in seen[ch])
        for ch in '其中色散分量液体求解需要最后结果':
            assert ch in seen and any('Regular' in f and sz<=10.31 for f,sz in seen[ch]),(ch,seen.get(ch))
        for ch in '表动':
            assert any('Semibold' in f for f,sz in seen[ch]),(ch,seen[ch])
        print('heading',seen['动'],'body',seen['其'],seen['求'],seen['最'],'short caption',seen['果'])
    for i in [0,1]:
        img=d[i].render(scale=2).to_pil()
        width,height=img.size
        from PIL import ImageChops
        left=img.crop((0,height-70,width//2,height))
        right=img.crop((width//2,height-70,width,height))
        diff=ImageChops.difference(left,right)
        assert min(right.convert('L').getextrema())<210 and sum(k*n for k,n in enumerate(diff.convert('L').histogram()))/((width//2)*70)<6
        if i==0: img.save(f'build/proof-test-{mode}.png')
