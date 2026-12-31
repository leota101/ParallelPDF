"""Line-delimited UTF-8 JSON protocol shared with the Swift backend."""
import sys
import json
from pathlib import Path
import re
from collections import Counter


def send(obj):
    sys.stdout.write(json.dumps(dict(obj),ensure_ascii=False,separators=(",",":"))+"\n")
    sys.stdout.flush()


def linked(a,b):
    if any(t.heading or t.caption or t.label or len(t.text)<25 or t.lead and t is b for t in (a,b)):
        return False
    if abs(a.rows[-1].size-b.rows[0].size)>.8:
        return False
    return bool(re.search(r"[\w,\u00ad-]$",a.text) and re.match(r"^[a-z]",b.text))


def break_translation(value,source,left):
    from geometry import TAG
    counts = Counter(TAG.findall(left))
    whole = list(TAG.finditer(value))
    ratio = len(left)/len(source)
    safe = [i for i in range(1,len(value)) if not any(m.start()<i<m.end() for m in whole)
            and Counter(m[0] for m in whole if m.end()<=i)==counts
            and not (value[i-1].isascii() and value[i-1].isalnum() and value[i].isascii() and value[i].isalnum())]
    if not safe:
        return None
    pos = min(safe,key=lambda i:abs(i-len(value)*ratio)+(0 if value[i-1] in "。；，、！ " else 5))
    return value[:pos].strip(),value[pos:].strip()


def segments(text):
    """Prefer sentence boundaries. Do not cut a marker, scientific term or figure legend."""
    while len(text)>1640:
        stops = [m.end() for m in re.finditer(r"(?:[.!?](?:\[\[C\d+\]\])?\s+)(?=[A-Z])",text[:1580])]
        if not stops or stops[-1]<500:
            break
        yield text[:stops[-1]].strip()
        text = text[stops[-1]:].strip()
    yield text


def page_protocol(blocks,following,page,total,refs,article,stats):
    from geometry import join,TAG
    pairs = {}
    prose = [b for b in blocks if not (b.heading or b.label or b.caption)]
    upcoming = [b for b in following if not (b.heading or b.label or b.caption)]
    for a,b in zip(prose,prose[1:]+upcoming[:1]):
        across = a is prose[-1] or a.rows[-1].col!=b.rows[0].col
        if across and linked(a,b) and not a.linked and a.rows[-1].base>300 and b.rows[0].base<a.rows[-1].base+20:
            pairs[id(a)] = b
            b.linked = True
    texts,plans = [],[]
    for b in blocks:
        if b.linked:
            continue
        other = pairs.get(id(b))
        text = join(b.text,other.text) if other else b.text
        text = text.replace("\u00ad","")
        start = len(texts)
        if b.lead and text.startswith(b.lead) and text[len(b.lead):].strip():
            texts.append(b.lead)
            texts.extend(segments(text[len(b.lead):].strip()))
        else:
            texts.extend([text] if b.caption else segments(text))
        plans.append((b,other,start,len(texts),text))
    glossary = {tag:article.marks.names[tag] for t in texts for tag in TAG.findall(t) if tag in article.marks.names}
    send(dict(page=page,total=total,texts=texts,symbols=glossary,references=int(refs),joined=len(pairs)))
    line = sys.stdin.readline()
    if not line:
        raise EOFError()
    translated = json.loads(line)
    if not isinstance(translated,list) or len(translated)!=len(texts):
        raise ValueError("protocol")
    for b,other,i,j,src in plans:
        parts = [t.strip() if isinstance(t,str) else "" for t in translated[i:j]]
        val = " ".join(parts)
        tags = TAG.findall(val)
        old = TAG.findall(src)
        if (not all(parts) or Counter(tags)!=Counter(old) or any(t not in glossary for t in tags)
                or [t for t in tags if t.startswith("[[C")] != [t for t in old if t.startswith("[[C")]
                or (val.startswith("[[C") and not src.startswith("[[C"))):
            stats["protected"]+=1
            continue
        if b.lead and j-i>1:
            b.lead = parts[0]
        else:
            b.lead = ""
        if other:
            result = break_translation(val,src,b.text)
            if not result or not all(result):
                stats["protected"]+=1
                continue
            b.value,other.value = result
            stats["joined"] += 1
        else:
            b.value = val


def run(src,target,images,font_path=None):
    import pypdfium2 as pdf
    from geometry import Article
    from compose import Output
    from ocr import LocalOCR
    article = Article()
    stats = Counter(done=0,labels=0,joined=0,citations=0,protected=0,tight=0,blank=0,rotated=0)
    detector = LocalOCR()
    with pdf.PdfDocument(src) as document:
        total = len(document)
        writer = Output(src,font_path)
        def read(index):
            if index>=total:
                return [],False
            p = document[index]
            try:
                if p.get_rotation():
                    stats["rotated"]+=1
                return article.analyze(p,images,detector if images else None)
            finally:
                p.close()
        blocks,refs = read(0)
        for index in range(total):
            following,next_refs = read(index+1)
            if not blocks and not refs:
                stats["blank"]+=1
            stats["labels"] += sum(b.label for b in blocks)
            page_protocol(blocks,following,index+1,total,refs,article,stats)
            p = document[index]
            try:
                writer.draw(p,index,blocks,article.marks,stats)
            finally:
                p.close()
            blocks,refs = following,next_refs
        if not stats["done"]:
            send({"error":"没有可排入的译文。请确认 PDF 可选取文字、接口能返回中文，或按需开启本机 OCR。"})
            return 2
        writer.save(target)
    with pdf.PdfDocument(target) as check:
        if len(check)!=total:
            raise ValueError("page count")
    stats.update(total=total,refPages=article.refpages,ocrErrors=detector.errors)
    send(stats)
    return 0


if __name__=="__main__":
    sys.stdout.reconfigure(encoding="utf-8",newline="\n")
    sys.stdin.reconfigure(encoding="utf-8")
    try:
        src,target,flag = sys.argv[1:]
        if Path(src).resolve()==Path(target).resolve() or Path(target).exists():
            raise FileExistsError(target)
        sys.exit(run(src,target,flag=="1"))
    except (EOFError,BrokenPipeError):
        sys.exit(2)
    except Exception as error:
        hints = {"PdfiumError":"PDF 已加密或损坏", "FileNotFoundError":"源文件或引擎资源缺失",
                 "PermissionError":"无法读写临时文件", "MemoryError":"内存不足", "ModuleNotFoundError":"安装包组件缺失"}
        send({"error":"Windows 排版失败 · "+hints.get(type(error).__name__,type(error).__name__)})
        sys.exit(1)
