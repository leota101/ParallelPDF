"""PDF output. Left page stays vector. Right page is a clean raster plus embedded text."""
import io
import re
from statistics import median
from pathlib import Path
from fontTools import subset
from fontTools.ttLib import TTFont
from pypdf import PdfReader, PdfWriter
from pypdf.generic import (NameObject as N, NumberObject as I, ArrayObject as A, DictionaryObject as D,
                           DecodedStreamObject, RectangleObject)
from pypdfium2 import raw
from geometry import TAG


def obj(**kw):
    return D({N("/"+key):v for key,v in kw.items()})


def arr(items):
    return A(I(x) for x in items)


def stream(writer,data,**params):
    block = DecodedStreamObject()
    block.set_data(data)
    block = block.flate_encode()
    block.update(obj(**params))
    return writer._add_object(block)


class Font:
    def __init__(self, path):
        self.face = TTFont(path,recalcTimestamp=False)
        cmap = self.face.getBestCmap()
        metric = self.face["hmtx"].metrics
        self.width = {chr(c):metric[g][0]/self.face["head"].unitsPerEm for c,g in cmap.items() if c<=65535}
        self.used = {32}

    def length(self,s):
        return sum(self.width.get(c,1) for c in s)

    def encode(self,s):
        data = "".join(c if c in self.width else "□" for c in s)
        self.used.update(map(ord,data))
        return data.encode("utf-16be").hex()

    def embed(self,writer,reference):
        sub = subset.Subsetter()
        sub.populate(unicodes=self.used)
        sub.subset(self.face)
        output = io.BytesIO()
        self.face.save(output)
        buf = output.getvalue()
        cmap = self.face.getBestCmap()
        gids = bytearray((max(self.used)+1)*2)
        widths = A()
        for uid in sorted(self.used):
            if uid not in cmap:
                continue
            gid = self.face.getGlyphID(cmap[uid])
            gids[uid*2:uid*2+2] = gid.to_bytes(2,"big")
            width = round(self.width[chr(uid)]*1000)
            if width!=1000:
                widths.extend([I(uid),arr([width])])
        family = N("/PARPDF+NotoSansSC-Regular")
        descriptor = obj(Type=N("/FontDescriptor"), FontName=family, Flags=I(4), ItalicAngle=I(0),
                         FontBBox=arr([-1002,-1048,2928,1808]), Ascent=I(880), Descent=I(-120), CapHeight=I(733),
                         StemV=I(80), FontFile2=stream(writer,buf,Length1=I(len(buf))))
        from pypdf.generic import TextStringObject as S
        cid = obj(Type=N("/Font"),Subtype=N("/CIDFontType2"),BaseFont=family,
                  CIDSystemInfo=obj(Registry=S("Adobe"),Ordering=S("Identity"),Supplement=I(0)),
                  CIDToGIDMap=stream(writer,bytes(gids)), FontDescriptor=writer._add_object(descriptor),DW=I(1000),W=widths)
        mapping = b"""/CIDInit /ProcSet findresource begin
12 dict begin begincmap
/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def
/CMapName /Adobe-Identity-UCS def /CMapType 2 def
1 begincodespacerange <0000> <FFFF> endcodespacerange
1 beginbfrange <0000> <FFFF> <0000> endbfrange
endcmap CMapName currentdict /CMap defineresource pop end end"""
        reference.update(obj(Type=N("/Font"),Subtype=N("/Type0"),BaseFont=family,Encoding=N("/Identity-H"),
                             DescendantFonts=A([writer._add_object(cid)]), ToUnicode=stream(writer,mapping)))


TOKEN = re.compile(TAG.pattern+r"|[a-zA-Z0-9]+(?:[./−–-][a-zA-Z0-9]+)*%?|.",re.S)
CLOSE = set("。，：、；）】,.;:！？”%°")
OPEN = set("（【“(")


def tokenize(text,marks,font):
    for m in TOKEN.finditer(text):
        t = m[0]
        runs = marks.runs.get(t,[(t,1,0)])
        w = 0
        atoms = []
        prior = 0
        for part,factor,shift in runs:
            if prior*shift>=0:
                x = w
            atoms.append((x,part,factor,shift))
            w = max(w,x+font.length(part)*factor)
            prior = shift
        yield (t,w,atoms)


def wrap(tokens,limit):
    lines, line, width = [],[],0
    for token in tokens:
        t,w,_ = token
        if w>limit:
            return None
        if line and width+w>limit:
            carry = []
            if (t in CLOSE or t.startswith("[[C") or line[-1][0] in OPEN) and len(line)>1:
                carry = [line.pop()]
            lines.append(line)
            line = carry
            width = sum(a[1] for a in line)
            if width+w>limit:
                return None
        if not line and t.isspace():
            continue
        line.append(token)
        width += w
    if line:
        lines.append(line)
    return lines


def fit(b,font,marks):
    x,y,r,bottom = b.rect
    rows = b.rows
    em = median(z.size for z in rows)
    tokens = list(tokenize(b.value,marks,font))
    # Keep the translated lines inside the original paragraph and the column gutter.
    box_h = max(em,bottom-y+.22*em)
    box_w = r-x+.5
    size = min(em*1.03,42)
    while size>=min(em*.64, max(5,em*.72)):
        lines = wrap(tokens,box_w/size)
        if lines and (1+1.18*(len(lines)-1))*size <= box_h+.25:
            leading = min(1.46*size,(box_h-size)/max(1,len(lines)-1))
            return size,leading,lines
        size *= .965
    return None


def background(bits,w,h,g):
    # Use the dominant colour around the line so coloured callouts keep their tint.
    from collections import Counter
    count = Counter()
    for fy in (g.y-.35, g.b+.35):
        y = min(bits.height-1,max(0,round(fy*bits.height/h)))
        for k in range(16):
            x = min(bits.width-1,max(0,round((g.x+(g.r-g.x)*k/16)*bits.width/w)))
            start = y*bits.stride+3*x
            count[tuple(bits.buffer[start:start+3])] += 1
    return count.most_common(1)[0][0]


class Output:
    def __init__(self,source,font_path=None):
        self.src = PdfReader(source)
        if self.src.is_encrypted and not self.src.decrypt(""):
            raise ValueError("encrypted")
        self.writer = PdfWriter()
        self.font = Font(font_path or Path(__file__).with_name("ParallelSC.ttf"))
        self.font_obj = D()
        self.font_ref = self.writer._add_object(self.font_obj)

    def draw(self,pg,index,blocks,marks,stats):
        w,h = pg.get_size()
        source = self.src.pages[index]
        for key in ("/Annots","/AA","/B","/Metadata","/Thumb","/PresSteps","/PieceInfo"):
            source.pop(key,None)
        if source.rotation:
            source.transfer_rotation_to_content()
        page = self.writer.add_page(source)
        l,bottom,_,_ = pg.get_bbox() if not pg.get_rotation() else source.cropbox
        content = page.get_contents()
        original = content.get_data() if content is not None else b""
        resources = D(page["/Resources"].get_object()) if "/Resources" in page else D()
        page[N("/Resources")] = resources
        for r in ("/Font","/XObject"):
            resources[N(r)] = D(resources[r].get_object()) if r in resources else D()
        fontname,imgname = "/PPFont","/PPImage"
        while fontname in resources["/Font"]:
            fontname += "Z"
        while imgname in resources["/XObject"]:
            imgname += "Z"
        resources["/Font"][N(fontname)] = self.font_ref
        for key in ("/MediaBox","/CropBox","/TrimBox","/BleedBox","/ArtBox"):
            page[N(key)] = RectangleObject([0,0,w*2,h])
        prefix = f"q 0 0 {w:.4f} {h:.4f} re W n 1 0 0 1 {-float(l):.4f} {-float(bottom):.4f} cm\n".encode()
        cmds = [f"\nQ q 1 0 0 1 {w:.4f} 0 cm 0 0 {w:.4f} {h:.4f} re W n"]
        scale = min(2.25,(12e6/(w*h))**.5)
        bits = pg.render(scale=scale,draw_annots=False,may_draw_forms=False,rev_byteorder=True,
                         force_bitmap_format=raw.FPDFBitmap_BGR)
        try:
            data = bytes(bits.buffer)
            if bits.stride!=3*bits.width:
                data = b"".join(data[i:i+bits.width*3] for i in range(0,len(data),bits.stride))
            image = stream(self.writer,data,Type=N("/XObject"),Subtype=N("/Image"),Width=I(bits.width),
                           Height=I(bits.height),ColorSpace=N("/DeviceRGB"),BitsPerComponent=I(8))
            resources["/XObject"][N(imgname)] = image
            cmds.append(f"q {w:.4f} 0 0 {h:.4f} 0 0 cm {imgname} Do Q")
            letters = []
            for block in blocks:
                if not block.value:
                    continue
                result = fit(block,self.font,marks)
                if not result:
                    stats["tight"] += 1
                    continue
                size,leading,lines = result
                x,y,r,b = block.rect
                # Draw masks line by line. Never cover a whole multi-column rectangle.
                for row in block.rows:
                    color = background(bits,w,h,row)
                    rgb = " ".join(f"{v/255:.3f}" for v in color)
                    cmds.append(f"{rgb} rg {row.x-.88:.2f} {h-row.b-.84:.2f} {row.r-row.x+1.76:.2f} {row.b-row.y+1.68:.2f} re f")
                ink = "1 1 1" if sum(color)<330 else ".085 .085 .10"
                title = block.heading
                baseline = h-y-.82*size
                n = 0
                letters.append(f"q {ink} rg {ink} RG BT")
                for j,line in enumerate(lines):
                    offset = 0
                    for key,width,atoms in line:
                        bold = title or n<len(block.lead) or (block.caption and j==0 and n<3)
                        for dx,s,ratio,shift in atoms:
                            xx = x+(offset+dx)*size
                            yy = baseline-j*leading+shift*size
                            letters.append(f"{2 if bold else 0} Tr {size*.019:.3f} w {fontname} {size*ratio:.3f} Tf 1 0 0 1 {xx:.3f} {yy:.3f} Tm <{self.font.encode(s)}> Tj")
                        n += len(key)
                        offset += width
                letters.append("ET Q")
                stats["done"] += 1
                stats["citations"] += block.value.count("[[C")
            cmds += letters+["Q\n"]
            page[N("/Contents")] = stream(self.writer,prefix+original+"\n".join(cmds).encode("ascii"))
        finally:
            bits.close()

    def save(self,target):
        self.font.embed(self.writer,self.font_obj)
        self.writer.write(target)
        self.src.close()
        self.writer.close()
