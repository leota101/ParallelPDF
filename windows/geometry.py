"""Read the PDF text layer. All internal coordinates are in points from the top left."""
from collections import defaultdict
import ctypes as ct
from dataclasses import dataclass
import re
from statistics import median
import unicodedata
from pypdfium2 import raw

REFERENCE = re.compile(r"^[.·•▪■◾◆●‣*\s]*(?:(?:section )?[\d.IVX]+[.)]?\s+)?(?:(?:supplementary|additional|supporting|list of)\s+)?(?:references?(?: and notes)?|bibliography|works cited|literature cited|参考文献)\s*[.:：]?$", re.I)
RESUME = re.compile(r"^(?:[0-9.]+\s+)?(?:methods(?: and materials)?|results(?: and discussion)?|discussion|materials and methods|experimental(?: section)?|acknowledg[e]?ments?|conclusions?|author contributions?|competing interests?|declaration of interests|data (?:and code )?availability|supporting information|supplementary (?:information|material[s]?|methods|figures?)|appendix(?: [A-Z])?|STAR.?METHODS|extended data fig\.? \d+.*)[.:]?$", re.I)
CAPTION = re.compile(r"^(?:(?:Extended data|Supplementary)\s+)?(?:fig(?:ure)?\.?|table)\s*[S\dIVX]+(?=[.: |]|$)", re.I)
PANEL = re.compile(r"(?:^|\s)(?:\(([A-Za-z])\)|([a-z]),)(?=\s|[A-Z])")
SKIP = re.compile(r"(?:springer nature.*(?:terms|rights)|terms of use apply|all rights reserved|content courtesy of|©\s*\d{4}|^https?://|^doi\s*:|creativecommons\.org|^downloaded from|^please cite this article|^this article is distributed)", re.I)
HEADING = re.compile(r"^(?:article|research article|highlights|graphical (?:abstract|summary)|authors|correspondence|in brief|introduction|summary|abstract|keywords|results(?: and discussion)?|discussion|methods|conclusions?|experimental section|published online.*|data availability|materials and methods)$", re.I)
TAG = re.compile(r"\[\[[MC]\d+\]\]")


@dataclass
class Glyph:
    text: str
    x: float
    y: float
    r: float
    b: float
    base: float
    size: float
    bold: bool = False
    gap: bool = False


@dataclass
class Row(Glyph):
    label: bool = False
    head: bool = False
    col: int = 0
    first: str = ""


@dataclass
class Block:
    rows: list
    text: str
    heading: bool = False
    label: bool = False
    caption: bool = False
    value: str = ""
    linked: bool = False
    lead: str = ""

    @property
    def rect(self):
        return bounds(self.rows)


def bounds(items):
    return (min(g.x for g in items), min(g.y for g in items), max(g.r for g in items), max(g.b for g in items))


class Marks:
    def __init__(self):
        self.names = {}
        self.runs = {}

    def add(self, name, runs, kind="M"):
        tag = f"[[{kind}{len(self.names)+1}]]"
        self.names[tag] = name
        self.runs[tag] = runs
        return tag


def glyphs(page):
    left, _, _, top = page.get_bbox()
    text = page.get_textpage()
    matrix, ox, oy = raw.FS_MATRIX(), ct.c_double(), ct.c_double()
    result, gap = [], False
    try:
        for i in range(text.count_chars()):
            code = raw.FPDFText_GetUnicode(text, i)
            if code == 2 and result and text.get_text_range(i,1) == "\ufffe":
                result[-1].text += "\u00ad"
                result[-1].r = max(result[-1].r, text.get_charbox(i)[2]-left)
                continue
            if not code or code > 0x10ffff:
                continue
            char = chr(code)
            if char.isspace() or code < 32:
                gap |= char in " \t\xa0"
                continue
            raw.FPDFText_GetMatrix(text, i, ct.byref(matrix))
            if abs(matrix.b) > abs(matrix.a) * 0.15 or not raw.FPDFText_GetCharOrigin(text, i, ct.byref(ox), ct.byref(oy)):
                gap = False
                continue
            x, y, r, b = text.get_charbox(i)
            size = abs(matrix.d) * raw.FPDFText_GetFontSize(text, i)
            if size < 2 or size > 100:
                size = max(3, (b-y)*1.3)
            if r <= x and char not in "\ufffe\u00ad":
                continue
            if char in "\ufffe\u00ad":
                char = "\u00ad"
            if char in "ﬃﬄﬁﬂﬀ":
                char = unicodedata.normalize("NFKC", char)
            weight = raw.FPDFText_GetFontWeight(text,i)
            buf = ct.create_string_buffer(120)
            flags = ct.c_int()
            raw.FPDFText_GetFontInfo(text,i,buf,len(buf),ct.byref(flags))
            bold = weight>=600 or bool(re.search(b'Bold|Demi|Black|Heavy|SemiBold',buf.value,re.I))
            result.append(Glyph(char,x-left,top-b,r-left,top-y,top-oy.value,size,bold,gap))
            gap = False
    finally:
        text.close()
    return result


def tagged(group, marks):
    em = median(g.size for g in group)
    base = median(g.base for g in group if g.size >= em*.92)
    out, j, first = "", 0, ""
    while j < len(group):
        g = group[j]
        shift = (base-g.base)/em
        if abs(shift) > .15 and g.size < em*.94:
            k = j+1
            while k < len(group) and abs(group[k].base-g.base)<em*.14 and group[k].size<em*.95:
                k += 1
            value = "".join(t.text for t in group[j:k])
            if value == "%1" and re.search(r"(?:cm|min|s|mol)$", out):
                value = "−1"
            power = shift > 0
            unit = re.search(r"(?<!\w)(?:cm|min|s|nm|mm|m|h|mol|kg|g|K|Hz|V|ml|W|A|°C)$",out)
            isotope = power and value.isdigit() and k<len(group) and group[k].text in "HCFPN" and not group[k].gap and g.gap and bool(out)
            if isotope:
                if g.gap and out:
                    if group[0].bold and out.endswith((".",":")) and not first:
                        first = out
                    out += " "
                out += marks.add("^{"+value+"}"+group[k].text,[(value,.67,.39),(group[k].text,1,0)])
                j = k+1
                continue
            if power and re.fullmatch(r"\d+(?:[–,−-]\d+)*",value) and out and not unit and not re.search(r"(?:[A-Z]|[γδαβλθ]|[\d.]+ )$",out):
                out += marks.add("reference "+value, [(value,.66,.39)], "C")
            else:
                stem = re.search(r"(?:(?:\d[\d,.]*\s+)?(?:[A-Za-zΑ-ω\d]+))$",out)
                prefix = stem[0] if stem and not g.gap and not (power and value.isdigit() and group[k:k+1] and group[k].text in 'HC') else ""
                if prefix:
                    out = out[:-len(prefix)]
                elif g.gap:
                    out += " "
                runs = [(prefix,1,0)] if prefix else []
                desc = prefix
                # Preserve paired scripts at their original x position.
                runs.append((value,.67,.39 if power else -.22))
                desc += ("^{" if power else "_{")+value+"}"
                if k < len(group) and group[k].x < group[k-1].r+.12*em and group[k].size < em*.94 and (base-group[k].base)*shift < 0:
                    runs.append((group[k].text,.67,-.22 if power else .39))
                    desc += ("_{" if power else "^{")+group[k].text+"}"
                    k += 1
                out += marks.add(desc, runs)
            j = k
            continue
        if j and (g.gap or g.x-group[j-1].r > em*.33) and g.text not in ",.;:!?)]" and not out.endswith((" ", "(", "[", "-")):
            out += " "
        if not g.bold and not first and j and group[0].bold and 3 <= len(out.strip()) <= 75 and out.strip().endswith((".",":")):
            first = out.strip()
        out += g.text
        j += 1
    text = out.strip()
    bold = sum(g.bold for g in group) > len(group)*.80
    return Row(text,*bounds(group),base,em,bold,first=first)


def text_rows(page, marks):
    # A PDF's newline hints can cut a sentence in two at an exponent.
    # Start with baseline clusters and reattach the smaller script runs by position.
    groups = defaultdict(list)
    for g in glyphs(page):
        groups[round(g.base*2)].append(g)
    fragments = []
    for line in groups.values():
        row = []
        for g in sorted(line,key=lambda g:g.x):
            if row and g.x-row[-1].r > max(4,min(row[-1].size,g.size)*.99):
                fragments.append(row)
                row = []
            row.append(g)
        if row:
            fragments.append(row)
    anchors = []
    for part in sorted(fragments,key=lambda p:-p[0].size):
        a,b = part[0],part[-1]
        candidates = []
        for dest in anchors:
            em = dest[0].size
            dy = abs(a.base-dest[0].base)
            if dy > em*(.58 if a.size < em*.91 else .14):
                continue
            dx = max(a.x-max(g.r for g in dest), min(g.x for g in dest)-b.r, 0)
            if dx < em*(.85 if dy<.15*em else .55):
                candidates.append((dy+dx, dest))
        if candidates:
            min(candidates,key=lambda p:p[0])[1].extend(part)
        else:
            anchors.append(part)
    # Joining a superscript may close a gap between two fragments.
    merged = []
    for group in sorted(anchors, key=lambda gs: (round(gs[0].base),min(g.x for g in gs))):
        if merged and abs(group[0].base-merged[-1][0].base)<.65:
            prev = merged[-1]
            if -.7 < min(g.x for g in group)-max(g.r for g in prev)<max(group[0].size,prev[0].size)*.96:
                prev.extend(group)
                continue
        merged.append(group)
    rows = []
    for group in merged:
        group.sort(key=lambda g:(round(g.x,1),g.base))
        if len(group)>1 or group[0].text.isalnum():
            rows.append(tagged(group,marks))
    return sorted(rows,key=lambda g:(round(g.base,1),g.x))


def join(a,b):
    if a.endswith("\u00ad"):
        return a[:-1]+("-" if re.search(r"(?:ISOS|active|high|low|small|long|large|non|single|multi|cross|light|short)\u00ad$",a) else "")+b
    if a.endswith("-"):
        keep = re.search(r"(?:[A-Z]+|active|high|low|small|non|large|single|short|cross|self|well|long|photo|light|field|time|charge|electron)-$",a)
        return (a if keep or not b[:1].islower() else a[:-1])+b
    return a+" "+b


def panels(text,marks):
    hits = list(PANEL.finditer(text))
    if len(hits)<2:
        return text
    for hit in reversed(hits):
        key = hit[1] or hit[2]
        prefix = f"({key})" if hit[1] else key+"，"
        tag = marks.add("figure panel "+key,[(prefix,1,0)])
        text = text[:hit.start()]+" "+tag+text[hit.end():]
    return text.strip()


class Article:
    def __init__(self):
        self.marks = Marks()
        self.refs = False
        self.refpages = 0

    def analyze(self,page,images,ocr=None):
        w,h = page.get_size()
        if page.get_rotation():
            return [],False
        rows = text_rows(page,self.marks)
        if ocr:
            rows += ocr(page,rows)
        prose = [g for g in rows if len(g.text)>24 and g.r-g.x>w*.16 and g.size>=6]
        size = median(g.size for g in prose) if prose else 10
        left = [g for g in prose if g.r<w*.54 and g.x<w*.30]
        right = [g for g in prose if g.x>w*.46 and g.r>w*.7]
        split = len(left)>=2 and len(right)>=2 and (len(left+right)>=len(prose)*.40 or len(left)>=6 and len(right)>=6)
        divider = (median(g.r for g in left)+median(g.x for g in right))/2 if split else w
        # A wide caption above a strip of justified columns often accompanies
        # a vector plot whose legend consists of many short text objects.
        figures = []
        for cap in rows:
            if not CAPTION.match(cap.text) or cap.x>w*.25 or cap.y<h*.27:
                continue
            if not any(g.r>w*.54 and abs(g.x-cap.x)<5 and 0<g.base-cap.base<90 for g in rows):
                continue
            band = [g for g in rows if h*.11<g.base<cap.y]
            body = [g.b for g in band if g.r-g.x>w*.3 and len(g.text)>43 and g.size>cap.size*.94]
            edge = max(body,default=h*.11)
            if cap.y-edge>h*.13 and sum(g.y>edge and len(g.text)<25 for g in band)>=8:
                figures.append((0,edge+1,w,cap.y-1))
        # Wide headers and abstracts span two columns. Rejoin the pieces of
        # justified lines only when at least three lie inside the same gutter.
        aligned = defaultdict(list)
        for g in rows:
            aligned[(round(g.base),int(split and g.x>=divider-2))].append(g)
        for same in aligned.values():
            if len(same)<3 or max(g.size for g in same)-min(g.size for g in same)>.8:
                continue
            same.sort(key=lambda r:r.x)
            if any(not 0<=b.x-a.r<1.48*a.size for a,b in zip(same,same[1:])):
                continue
            if sum(bool(re.search("[a-z]{3}",g.text)) for g in same)<3:
                continue
            g = same[0]
            g.text = " ".join(r.text for r in same)
            g.x,g.y,g.r,g.b = bounds(same)
            for r in same[1:]:
                rows.remove(r)
        for obj in page.get_objects(filter=[raw.FPDF_PAGEOBJ_IMAGE],max_depth=1):
            x,y,r,b = obj.get_bounds()
            l,_,_,t = page.get_bbox()
            if w*h*.009<(r-x)*(b-y)<w*h*.65:
                figures.append((x-l,t-b,r-l,t-y))
        for g in rows:
            if re.match(r"graphical (abstract|summary)$",g.text,re.I):
                foot = [s.y for s in rows if s.y>g.b and re.match(r"highlights|key points",s.text,re.I)]
                side = [s.x for s in rows if s.x>g.r and abs(g.base-s.base)<g.size]
                if foot:
                    figures.append((g.x-4,g.b,min(side,default=w*.69)-2,min(foot)))
        for g in rows:
            g.col = int(split and g.x>=divider-2)
            g.head = bool(HEADING.match(g.text) or g.size>=size*1.42 or (g.bold and len(g.text)<95 and not g.text.endswith(".")))
            g.label |= any(x<=(g.r+g.x)/2<=r and y<=(g.y+g.b)/2<=b for x,y,r,b in figures) and not CAPTION.match(g.text)
        rows.sort(key=lambda s:(s.col,s.base,s.x))
        kept,skip = [],0
        byline = False
        for g in rows:
            t = g.text
            if REFERENCE.match(t):
                self.refs = True
            elif self.refs and RESUME.match(t):
                self.refs = False
            if self.refs:
                skip += 1
                continue
            if re.match(r"^([A-Z][a-z]+ [A-Z][a-z]+,\s*\[\[[CM]\d+\]\]\s*){2}",t):
                continue
            if t=="ll" or (g.y>h*.87 and re.search(r"et al\.,|data mining|rights are reserved",t,re.I)):
                continue
            if (g.y<h*.042 or g.b>h*.953) and not re.match(r"published online",t,re.I):
                byline = True
                continue
            if byline:
                if g.head or g.size>size*.98 or g.y>h*.38:
                    byline = False
                else:
                    continue
            if re.match(r"^\[\[M\d+\]\](?:[A-Z]\w* )*(?:Center|Centre|Department|School|Institute|Laboratory|University|Lead contact)",t):
                continue
            if SKIP.search(t) or "@" in t and re.search(r"@\w+\.",t) or "http" in t.lower():
                continue
            if g.label and not images:
                continue
            if not g.head and not CAPTION.match(t) and len(t)<25 and (g.size<size*.82 or g.r-g.x<w*.08) and not any(
                abs(g.base-z.base-g.size*1.32)<.48*g.size and abs(z.x-g.x)<1.7*g.size
                and (z.text.startswith("•") or z.r-z.x>w*.20) and abs(z.size-g.size)<.12*g.size
                for z in rows):
                if not images: continue
                g.label = True
            if not images: g.label = False
            if not re.search(r"[a-zA-Z]{2}",t) and not re.search(r"\[\[[MC]",t):
                continue
            if re.search(r"(?:=|∑|∂|≈|∫)",t) and len(re.findall(r"\b[a-z]{3,}\b",t))<2:
                continue
            kept.append(g)
        if skip:
            self.refpages += 1
        blocks = []
        for g in kept:
            last = blocks[-1] if blocks else None
            if last and not (g.label or last.label):
                p = last.rows[-1]
                em = max(g.size,p.size)
                gap = (g.base-p.base)/em
                indent = (g.x-last.rows[0].x)/em
                match = (p.col==g.col and .72<gap<1.76 and abs(indent)<1.86 and abs(g.size-p.size)<.16*em)
                forced = CAPTION.match(g.text) or g.first or g.text.startswith(("•","▪","●"))
                heading = g.head!=last.heading and not last.caption and not p.text.endswith("\u00ad")
                paragraph = (not last.caption and re.search(r"[.!?][\"']?$",p.text) and
                             ((indent>.67 and not last.rows[0].text.startswith('•')) or gap>1.52 or p.r-p.x < .76*(last.rect[2]-last.rect[0])))
                if not last.caption and re.search(r"[.!?](?:\[\[C\d+\]\])?$",p.text) and g.x-p.x>em*.70 and not last.rows[0].text.startswith("•"):
                    paragraph = True
                if match and not (forced or heading or paragraph):
                    last.text=join(last.text,g.text)
                    last.rows.append(g)
                    continue
            caption = bool(CAPTION.match(g.text))
            blocks.append(Block([g],g.text,g.head and not caption,g.label,caption,lead=g.first))
        result = []
        for b in blocks:
            def paired(m):
                symbol = {"gamma":"γ","sigma":"σ","alpha":"α","theta":"θ","beta":"β"}.get(m[1],m[1])
                return self.marks.add(symbol+"_{"+m[2]+"}^{"+m[3]+"}",[(symbol,1,0),(m[2],.67,-.22),(m[3],.67,.39)])
            b.text = re.sub(r"(?:\\\()?\\?(gamma|sigma|alpha|theta|beta|[α-ωa-zA-Z])_\{(\w+)\}\^\{(\w+)\}(?:\\\))?", paired, b.text)
            if b.caption:
                b.text = panels(b.text,self.marks)
            plain = TAG.sub("",b.text)
            if not re.search("[A-Za-z]{2,}",plain) or (not b.label and not b.heading and not b.caption and not re.search(r"[a-z]{3}",plain)):
                continue
            if re.fullmatch(r"(?:[A-Z][a-z]+[ ,.*\d]+){3,}[A-Za-z .,\d]*",plain) and "," in plain and not b.heading:
                continue
            result.append(b)
        return result, bool(skip)
