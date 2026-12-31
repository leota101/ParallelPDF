"""Offline citation and fallback tests. Run from the source directory."""
import json,re,subprocess,ctypes
from pathlib import Path
import pypdfium2 as pdf
from pypdfium2 import raw

def render(change):
    out='build/ref-'+change+'.pdf'
    p=subprocess.Popen(['build/ParallelPDF','build/cite.pdf',out,'0'],stdin=-1,stdout=-1,stderr=-3,text=True)
    req=json.loads(p.stdout.readline())
    assert req['references']>=2 and not any('bibliography' in t for t in req['texts']), req
    texts=req['texts']; pairs=[]
    for t in texts:
        tags=re.findall(r'\[\[[CM]\d+\]\]',t)
        if t.startswith('Work on'):
            assert [req['symbols'][q] for q in tags]==['reference 1–3','reference 4,5','reference 7'],req
            a,b,c=tags
            if change=='missing':c=''
            if change=='reorder':a,b=b,a
            if change=='duplicate':a=a+a
            value='过去十年间，研究人员对这类器件'+a+'的关注持续增加'+b+'。新方法改善了化学稳定性。'+c+'这种影响能够长期维持。'
            if change=='leading':value=a+value.replace(a,'')
            if change=='pile':value='研究结果说明了这一点。'+a+b+c
            if change=='shift':value='研究证实了效果'+a+'。方法有效'+b+'。后续成果支持这一观点'+c+'。'
        elif t.startswith('These results'):
            assert [req['symbols'][q] for q in tags]==['reference 8,9']
            value='已有两项独立研究证实了这一结果。'+tags[0]
        elif t.startswith('An absorption'):
            assert req['symbols'][tags[0]]=='1,033 cm^{−1}',req
            value='在'+tags[0]+'处出现吸收峰，证实了这一归属。'
        elif t.startswith('The comparison'):
            assert not tags,t
            value='本次比较涉及23个薄膜和8个参照样品。'
        else: raise AssertionError(t)
        pairs.append(value)
    print(json.dumps(pairs),file=p.stdin,flush=True)
    stats=json.loads(p.stdout.readline())
    assert p.wait()==0 and stats['tight']==0 and stats['protected']==int(change!='valid'),stats
    assert stats['citations']==(4 if change=='valid' else 1),stats
    d=pdf.PdfDocument(out)
    pg=d[0]
    if change=='valid':pg.render(scale=2.1).to_pil().save('build/cite.png')
    text=pg.get_textpage()
    blue=[]; body=[]
    for i in range(text.count_chars()):
        x=ctypes.c_double();y=ctypes.c_double()
        raw.FPDFText_GetCharOrigin(text,i,x,y)
        if x.value<pg.get_size()[0]/2:continue
        rgba=[ctypes.c_uint() for _ in range(4)]
        raw.FPDFText_GetFillColor(text,i,*rgba)
        m=raw.FS_MATRIX();raw.FPDFText_GetMatrix(text,i,m)
        sz=abs(m.d)*raw.FPDFText_GetFontSize(text,i)
        c=chr(raw.FPDFText_GetUnicode(text,i))
        if [a.value for a in rgba][:3]==[10,84,148]:blue.append((c,x.value,y.value,sz))
        elif sz>0:body.append((x.value,y.value,sz))
    assert ''.join(t[0] for t in blue)==('1–34,578,9' if change=='valid' else '8,9'),blue
    assert all(any(0<x-s<5*w and .32<(y-t)/w<.45 and .64<z/w<.71 for s,t,w in body) for _,x,y,z in blue)
    print(change,'OK',stats['citations'],'groups,',stats['protected'],'preserved')
for change in ['valid','missing','reorder','duplicate','leading','pile','shift']:render(change)
