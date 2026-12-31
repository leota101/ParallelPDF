import Foundation
import AppKit
import PDFKit
import CoreText
import Vision

struct Failure: Error { let message: String; init(_ s: String) { message = s } }
func send(_ object: [String: Any]) throws {
    var data = try JSONSerialization.data(withJSONObject: object)
    data.append(10)
    FileHandle.standardOutput.write(data)
}

struct Line {
    var text: String
    var r: CGRect
    var ocr = false
    var pointSize: CGFloat = 0
    var sourceBold = false
    var lead = ""
    var scriptForms=[String:Formula]()
    var dateLabel:CGRect?
    var reservedTail=false
    var inFigure=false
    var vertical: Bool { r.height > r.width * 1.8 && text.count > 3 }
}
struct Block {
    var lines: [Line]
    var r: CGRect
    var text: String
    var label: Bool
    var heading: Bool
    var boldPrefix=0
}
private var patterns=[String:NSRegularExpression]()
func matches(_ s: String, _ regex: String) -> Bool {
    if patterns[regex] == nil {patterns[regex]=try? NSRegularExpression(pattern:regex)}
    return patterns[regex]?.firstMatch(in:s,range:NSRange(location:0,length:s.utf16.count)) != nil
}
// Keep a bibliography across columns and page boundaries. Section detection is
// deliberately anchored so that a prose mention of "references" cannot start it.
struct Bibliography {
    var active = false
    var pages = 0
    let start = #"(?i)^\s*(?:[.·•▪■◾◆●‣*]\s*)?(?:(?:section\s+)?(?:[0-9]+(?:\.[0-9]+)*|[IVXLCDM]+)[.)]?\s+)?(?:supplementary\s+|additional\s+|supporting\s+|list of\s+)?(?:references?(?:\s+and\s+notes)?|bibliography|literature cited|works cited|cited literature|references cited|参考文献)\s*[.:：]?\s*(?:\(?continued\)?)?$"#
    let end = #"(?i)^(?:(?:\d+|[IVX]+)[.)]?\s+)?(?:methods(?: and materials)?|materials and methods|experimental(?: section| details)?|results(?: and discussion)?|discussion|conclusions?|acknowledg(?:e)?ments?|author(?:s['’]?)? contributions?|author information|funding(?: sources?)?|competing interests?|conflicts? of interest|declaration of competing interest|data (?:and code )?availability(?: statement)?|code availability|additional information|supporting information|supplementary (?:information|material[s]?|methods|notes?|tables?|figures?|data)|appendi(?:x|ces)(?:\s+[A-Z0-9]+)?|biographies|ethical approval|致谢|附录|补充材料)\s*[:：.]?$|^(?:publisher['’]s note|open access this article|credit authorship contribution statement|extended data fig|appendix [a-z][.:]|supplementary (?:fig|table|note)[. ]+\d)\b"#
    func runningHead(_ l:Line,_ size:CGSize) -> Bool {
        let y=l.r.midY/size.height
        return (y<0.048 || y>0.94) && !matches(l.text,start) && !matches(l.text,end)
    }
    mutating func filter(_ lines:[Line],size:CGSize) -> (lines:[Line],skipped:Int) {
        let headers=lines.filter{matches($0.text,start)}
        if !active && headers.isEmpty {return (lines,0)}
        let w=size.width
        let prose=lines.filter{$0.text.count>=26 && $0.r.width>w*0.18 && !runningHead($0,size)}
        let left=prose.filter{$0.r.maxX<w*0.53 && $0.r.minX<w*0.33}
        let right=prose.filter{$0.r.minX>=w*0.47 && $0.r.maxX>w*0.69}
        let split=left.count>=2 && right.count>=2 && left.count+right.count>=prose.count/2
        let divider=split ? ((left.map{$0.r.maxX}.max() ?? w/2)+(right.map{$0.r.minX}.min() ?? w/2))/2 : w
        func column(_ l:Line) -> Int { split && l.r.minX>=divider-3 ? 1 : 0 }
        let ordered=lines.sorted {
            if column($0) != column($1) { return column($0)<column($1) }
            if $0.r.midY != $1.r.midY {return $0.r.midY>$1.r.midY}
            return $0.r.minX<$1.r.minX
        }
        var kept=[Line](),margin=[Line](),skipped=0
        for line in ordered {
            let t=line.text
            if runningHead(line,size) {margin.append(line);continue}
            if matches(t,start) {active=true}
            else if active && matches(t,end) {active=false}
            if active {skipped+=1} else {kept.append(line)}
        }
        if skipped>0 {pages+=1}
        if skipped==0 || kept.contains(where:{$0.text.count>5}) {kept+=margin}
        return (kept,skipped)
    }
}

// Measure the dominant text run, not the bounds of superscripts and subscripts.
// PDFKit may substitute fonts for embedded subsets. An absent font is not evidence of bold.
struct SourceStyle {
    var size:CGFloat = 0
    var bold = false
    var lead=""
    var scriptForms=[String:Formula]()
    var encoded:String?
    init(_ source:NSAttributedString?, _ range:NSRange, text:String,page:PDFPage) {
        guard let source=source, range.location != NSNotFound, range.location>=0,
              range.location<=source.length, range.length<=source.length-range.location else {return}
        let actual=(source.string as NSString).range(of:text,options:.literal,range:range)
        guard actual.location != NSNotFound else {return}
        var samples=[(CGFloat,Int)](), weight=0, strong=0
        var boldThrough=actual.location
        source.enumerateAttribute(.font,in:actual) { raw,sub,_ in
            guard let f=raw as? NSFont, f.pointSize.isFinite, f.pointSize>0 else {return}
            samples.append((f.pointSize,sub.length))
            weight+=sub.length
            if f.fontDescriptor.symbolicTraits.contains(.bold) || matches(f.fontName,"(?i)(bold|heavy|black)") {
                strong+=sub.length
                if sub.location==boldThrough {boldThrough=NSMaxRange(sub)}
            }
        }
        var n=0
        for (pt,len) in samples.sorted(by:{$0.0<$1.0}) {
            n+=len
            if n*2>weight {size=pt;break}
        }
        if matches(text,#"^[α-ωA-Za-z]?[).,;:]{1,3}[\d,–−-]+$"#),
           let peak=samples.map({$0.0}).max(),peak<size*1.9 {size=peak}
        bold=weight>0 && 10*strong>=9*weight
        if size>0 && samples.contains(where:{$0.0<size*0.85}) {
            encoded=encodeScientificRuns(text,source,actual,size,page)
            scriptForms=Notation.book.measured(text,source:source,actual:actual,em:size,page:page)
        }
        if let prefix=inlineHeading(text), (prefix.utf16.count-1<=boldThrough-actual.location || conventionalHeading(prefix)) {lead=prefix}
    }
}

// Do this before grouping so that a footer can never be attached to the last paragraph.
// In some journals the publisher puts the notice in several independent PDF text runs.
func withoutNotices(_ lines:[Line], _ size:CGSize) -> [Line] {
    let notice = #"(?i)^(?:content\s*(?:courtesy\s*of|provided\s*by|supplied\s*by|from)\s*springer\s*nature\b|(?:springer\s*nature[.,:; ]*)?terms\s*of\s*use\s*apply[.,; ]*(?:all\s*)?rights\s*reserved|(?:©|copyright\b).{0,140}\b(?:all\s*rights\s*reserved|springer\s*nature|elsevier\b|wiley\b)|内容由\s*Springer\s*Nature\s*提供)"#
    let piece = #"(?i)^(?:(?:content\s*)?(?:courtesy\s*of|provided\s*by|supplied\s*by)?\s*springer\s*nature|content\s*(?:courtesy\s*of|provided\s*by|supplied\s*by)?|terms\s*of\s*use(?:\s*apply)?|(?:all\s*)?rights\s*reserved|适用使用条款|保留所有权利)[,.;:，。 ]*$"#
    func margin(_ l:Line) -> Bool {
        l.r.midY<size.height*0.095 || l.r.midY>size.height*0.935 || l.vertical
    }
    let edges=lines.filter(margin).sorted {
        if $0.r.midY.rounded() != $1.r.midY.rounded() {return $0.r.midY>$1.r.midY}
        return $0.r.minX<$1.r.minX
    }
    let parts=edges.map{$0.text}.joined(separator:" ")
    let publisher=matches(parts,#"(?i)springer\s*nature|terms\s*of\s*use\s*apply|rights\s*reserved"#)
    return lines.filter { line in
        let t=line.text
        if matches(t,notice) {return false}
        guard margin(line) else {return true}
        if publisher && matches(t,piece) {return false}
        return !matches(t,#"(?i)^(?:©|copyright\s+©?)\s*(?:(?:[0-9]{4}|the authors?)\b)|\b(?:all\s*)?rights\s*reserved[., ]*$|\bterms\s*of\s*use\s*apply\b"#)
    }
}

// A PDF text range can contain several table cells, legends or columns.
// Use per-word selections, never individual glyph indices (ligatures and subset fonts).
let wordPattern = try! NSRegularExpression(pattern:"\\S+")
func nativeLines(_ page: PDFPage, _ box: CGRect, _ ink:InlineInk) -> [Line] {
    var lines = [Line]()
    let source=page.attributedString
    var range=NSRange(location:NSNotFound,length:0)
    func append(_ text: String, _ rect: CGRect) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = rect.intersection(box).offsetBy(dx:-box.minX, dy:-box.minY)
        guard !t.isEmpty, !b.isNull, b.width>0, b.height>0 else { return }
        if let last = lines.last, last.text == t, abs(last.r.minX-b.minX)<0.7, abs(last.r.midY-b.midY)<0.7 { return }
        if let last=lines.last, matches(t,"^[.,:;]$"), abs(last.r.midY-b.midY)<2, abs(last.r.maxX-b.minX)<2 {
            lines[lines.count-1].text+=t
            lines[lines.count-1].r=last.r.union(b)
        } else {
            let style=SourceStyle(source,range,text:t,page:page)
            let content=preserveMathInk(style.encoded ?? t,source,range,page,box,style.size,ink)
            lines.append(Line(text:content,r:b,pointSize:style.size,sourceBold:style.bold,lead:style.lead,scriptForms:style.scriptForms))
        }
    }
    for sel in page.selection(for:box)?.selectionsByLine() ?? [] {
        let rect=sel.bounds(for:page)
        guard let text=sel.string, rect.intersects(box) else {continue}
        let raw=text as NSString
        range=sel.numberOfTextRanges(on:page)>0 ? sel.range(at:0,on:page) : NSRange(location:NSNotFound,length:0)
        if publicationLine(text),matches(text,#"(?i)\bx{2}\s+x{2}"#),range.location != NSNotFound {
            let label=raw.range(of:#"(?i)^\s*published\s+online\s*[:：]"#,options:.regularExpression)
            let before=lines.count
            append(text,rect)
            if lines.count>before,label.location==0,let sub=page.selection(for:NSRange(location:range.location,length:label.length)),
               sub.string==raw.substring(with:label) {
                let r=sub.bounds(for:page).intersection(rect).offsetBy(dx:-box.minX,dy:-box.minY)
                if r.width>rect.width*0.25 && r.width<rect.width*0.9 {lines[before].dateLabel=r}
            }
            continue
        }
        // Keep dense peak lists in their original type. The end of a sentence
        // often shares a baseline with the first spectrum.
        if text.contains("NMR"),range.location != NSNotFound,
           sel.numberOfTextRanges(on:page)==1 {
            let spectrum=raw.range(of:#"\b(?:1H|13C|19F|31P)\s*NMR\s*\(\s*\d+(?:\.\d+)?\s*MHz\b"#,options:.regularExpression)
            if spectrum.location != NSNotFound && spectrum.location>2, spectrum.location<=range.length {
                let before=raw.substring(to:spectrum.location).trimmingCharacters(in:.whitespaces)
                if before.hasSuffix("."),let part=page.selection(for:NSRange(location:range.location,length:spectrum.location)),
                   part.string?.trimmingCharacters(in:.whitespaces)==before {
                    let bounds=part.bounds(for:page)
                    if bounds.width<rect.width && bounds.width>4 && rect.contains(CGPoint(x:bounds.midX,y:bounds.midY)) {
                        let prior=lines.count
                        append(before,bounds)
                        if lines.count>prior {lines[prior].reservedTail=true}
                        // Retain the original ink as a native exclusion for Vision.
                        let rest=CGRect(x:bounds.maxX,y:rect.minY,width:rect.maxX-bounds.maxX,height:rect.height)
                        append(raw.substring(from:spectrum.location),rest)
                        continue
                    }
                }
            }
        }
        let possibleOmission=matches(text,#"\S\s+[.,;:)]|[(]\s+|(?:\sand|\sor)\s{2,}"#)
        let probableByline=matches(text,#"(?:\b[A-Z][\p{L}-]+ [A-Z][\p{L}-]+ *\d[0-9, ]*.*){2}"#)
        let dense=rect.width<box.width*0.56 && raw.length>46 && rect.width<CGFloat(raw.length)*rect.height*0.55
        if probableByline || rect.width<rect.height*2 || !text.contains(" ") || sel.numberOfTextRanges(on:page) != 1 || (dense && !possibleOmission) {
            append(text,rect);continue
        }
        var pieces=[(String,CGRect)](), run="", area=CGRect.null, valid=true
        for m in wordPattern.matches(in:text,range:NSRange(location:0,length:raw.length)) {
            let word=raw.substring(with:m.range)
            guard NSMaxRange(m.range)<=range.length,
                  let part=page.selection(for:NSRange(location:range.location+m.range.location,length:m.range.length)),
                  part.string==word else { valid=false;break }
            let b=part.bounds(for:page)
            guard rect.intersects(b) else {valid=false;break}
            if !area.isNull && b.minX-area.maxX > (possibleOmission ? max(4.5,min(9,rect.height*0.59)) : max(5.5,min(11,rect.height*0.85))) {
                pieces.append((run,area)); run=""; area = .null
            }
            run += (run.isEmpty ? "" : " ")+word
            area=area.union(b)
        }
        if valid && !pieces.isEmpty {
            for (str,b) in pieces {append(str,b)}
            append(run,area)
        } else { append(text,rect) }
    }
    return ink.fill(joinInlineRuns(restoreReferences(lines)))
}

// PDFKit can split the same baseline at a switch from subscript to superscript.
// Join touching text runs before sorting by Y, otherwise the superscript can be read first.
func joinInlineRuns(_ lines:[Line]) -> [Line] {
    let symbol = #"[α-ωΑ-Ω∂∑∇]"#
    let power = #"^[−–-]\s?[0-9]"#
    if !lines.contains(where:{$0.text.contains("°") || $0.text.hasPrefix("=") || $0.text.hasPrefix("±") || $0.text.contains("[[C") || matches($0.text,symbol) || matches($0.text,power) || !$0.lead.isEmpty || $0.text.lowercased().hasPrefix("publish")}) {return lines}
    let order=lines.indices.sorted {lines[$0].r.minX<lines[$1].r.minX}
    var merged=lines, removed=Set<Int>()
    for (pos,i) in order.enumerated() {
        guard !removed.contains(i), !lines[i].vertical else {continue}
        var left=merged[i]
        for j in order.dropFirst(pos+1) {
            let right=lines[j], a=left.r, b=right.r
            let gap=b.minX-a.maxX
            if gap>9 {break}
            if removed.contains(j) || right.vertical {continue}
            let small=min(a.height,b.height), large=max(a.height,b.height)
            if gap < -large*0.63 || abs(a.midY-b.midY)>large*0.6 {continue}
            let lead=left.lead==left.text && !left.lead.isEmpty
            let date=(matches(left.text,#"(?i)^publish(?:ed)?$"#) && matches(right.text,#"(?i)^online\b"#)) ||
                (publicationLine(left.text) && matches(right.text,#"^(?:\d{1,2}\s+[A-Za-z]{3,9}|[A-Za-z]{3,9}\s+\d{1,2}),?\s+\d{4}"#))
            let punctuation=matches(right.text,#"^[.,;:)](?: |$)"#) && gap<1.5 && gap > -1.5 && left.text.count>2
            let scripts=matches(left.text,#"[α-ωΑ-Ω][A-Za-z]$"#) && matches(right.text,#"^[A-Za-z](?:[ ,.:;)]|$)"#)
            let relation=matches(right.text,#"^(?:=|±|≈|≤|≥)\s*\d"#) &&
                matches(left.text,#"(?:\([A-Za-zα-ω]{1,5}|\d[.]?\d*)$"#) && !left.reservedTail
            let degrees=(matches(left.text,#"\d$"#) && matches(right.text,#"^°"#)) ||
                (left.text.hasSuffix("°") && matches(right.text,#"^(?:[CF]\b|[.,，;:)])"#))
            let exponent=matches(right.text,power) && matches(left.text,#"(?i)(?:[mnuμk]?m|min|mol|[mμk]?s|[mk]?g|[mμ]?l|eV|Hz|K|V|A|W)$"#)
            if !scripts && !punctuation && (gap < -1.0 || b.maxX<=a.maxX) {continue}
            let overlap=min(a.maxY,b.maxY)-max(a.minY,b.minY)
            let afterCitation=left.text.hasSuffix("]]") && left.text.contains("[[C") && !left.text.hasPrefix("[[C")
            guard gap<=(lead || date || afterCitation ? min(9,large*0.82) : min(3.2,large*0.23)), overlap>small*0.54 else {continue}
            let trailer=scripts || exponent || degrees || matches(right.text,#"^[a-zA-Z0-9,.:;)]{1,3}$"#)
            guard abs(a.midY-b.midY)<large*(trailer ? 0.55:0.31),
                  lead || date || scripts || exponent || relation || degrees || punctuation || afterCitation || matches(String(left.text.suffix(14)),symbol) || matches(String(right.text.prefix(9)),symbol) else {continue}
            let tight=scripts || exponent || degrees || gap<=0.55 || matches(right.text,#"^[.,:;)]"#)
            left.text+=(tight ? "" : " ")+right.text
            left.r=a.union(b)
            if right.text.count>lines[i].text.count && right.pointSize>0 {left.pointSize=right.pointSize}
            left.sourceBold=left.sourceBold && right.sourceBold
            left.scriptForms.merge(right.scriptForms){a,_ in a}
            removed.insert(j)
        }
        merged[i]=left
    }
    return merged.indices.compactMap {removed.contains($0) ? nil : merged[$0]}
}

// Estimate each drawing's horizontal extent from its caption and the nearest
// aligned prose above it. A second pass catches plots with no caption on the page.
func figureRegions(_ lines:[Line], _ width:CGFloat, _ normal:CGFloat) -> [CGRect] {
    var regions=[CGRect]()
    for cap in lines where matches(cap.text,"(?i)^(?:extended data |supplementary )?fig(?:ure)?[. ]+S?[0-9]+(?:[ .|:]|$)") {
        let x = cap.r.minX-3
        let continuation=lines.contains { next in
            next.r.minX>cap.r.maxX+2 && abs(next.r.midY-cap.r.midY)<normal*0.4 &&
            next.r.width>width*0.25 && next.text.count>40 && abs(next.r.height-cap.r.height)<normal*0.075
        }
        let span = cap.r.width > width*0.59 || continuation ? width-x : max(cap.r.width+5,width*0.43)
        let boundary=lines.filter {
            $0.r.minY>cap.r.maxY && $0.r.width>span*0.62 && $0.text.count>48 &&
            $0.r.midX>=x && $0.r.midX<x+span && $0.r.height>=normal*0.85
        }.map{$0.r.minY}.min() ?? cap.r.maxY+width*0.8
        let h=boundary-cap.r.maxY
        if h>normal*3 {
            regions.append(CGRect(x:x,y:cap.r.maxY+0.5,width:span,height:h-0.5))
        }
    }
    return regions
}
func recognize(_ image: CGImage, _ size: CGSize, excluding native: [Line]) throws -> [Line] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = true
    request.minimumTextHeight = 0.003
    let handler=VNImageRequestHandler(cgImage:image)
    do {try handler.perform([request])}
    catch {
        request.recognitionLevel = .fast
        try VNImageRequestHandler(cgImage:image).perform([request])
    }
    var result = [Line]()
    for entry in request.results ?? [] {
        guard let candidate = entry.topCandidates(1).first, candidate.confidence > 0.35 else { continue }
        let n = entry.boundingBox
        let b = CGRect(x: n.minX*size.width, y:n.minY*size.height, width:n.width*size.width, height:n.height*size.height)
        if native.contains(where: { l in
            let overlap = l.r.intersection(b)
            return overlap.width*overlap.height > 0.2 * min(l.r.width*l.r.height,b.width*b.height)
        }) { continue }
        result.append(Line(text:candidate.string, r:b, ocr:true))
    }
    return result
}
func headingText(_ s:String) -> Bool {
    matches(s,"^(Received|Accepted|Published|Figure|Table|Check for|Fig[.])") || s.contains(" | ")
}
// Body, formula explanations and captions stay regular even when a raised glyph
// makes their selection taller. Reserve weight for a short, distinct heading or title.
func isHeading(_ line:Line, bodySize:CGFloat, width:CGFloat) -> Bool {
    let t=line.text
    guard line.lead.isEmpty, !line.ocr, !line.vertical, line.pointSize>0, bodySize>0,
          !headingText(t), !matches(t,#"(?i)^(?:fig(?:ure)?[. ]|table +|article$|where\b|here\b|to (?:solve|obtain|determine|calculate)\b|finally\b|thus\b|therefore\b|in (?:this|the)\b|which\b|by\b|using\b|and\b|or\b)"#),
          !matches(t,#"[=∑∫√±≈∂∇≤≥^₀-₉⁰¹²³⁴-⁹]|[,:;。.]$|[.!?]\s+[A-Z]"#) else {return false}
    let scale=line.pointSize/bodySize
    if scale>=1.025 && matches(t,#"(?i)^(?:(?:preparation|fabrication|synthesis|measurement|simulation|analysis) of .{2,49}|.{1,44} (?:measurements?(?: and analysis)?|characteri[sz]ation|preparation|fabrication|experiments?|analysis|spectroscopy|calculations?))$"#) {return true}
    if scale>=1.60 && t.count<=110 {return true}
    guard t.count<=65, t.split(separator:" ").count<=9,
          !matches(t,#"[α-ω,;:]|\b(?:is|are|was|were|has|have|can|will|denotes?|represents?|obtained)\b"#),
          t.first?.isLowercase != true else {return false}
    if line.sourceBold && scale>=0.97 {return true}
    // For subset fonts whose weight is unavailable, require both larger type and a short line.
    return scale>=1.19 && (line.r.width<width*0.39 || t.count<30 || scale>=1.26)
}
func blocks(_ lines: [Line], width: CGFloat, images: Bool) -> [Block] {
    let prose=lines.filter{!$0.ocr && $0.r.width>width*0.28 && $0.text.count>32}
    let body=prose.map{$0.r.height}.sorted()
    let normal=body.isEmpty ? width/57 : body[body.count/2]
    let sizes=prose.map{$0.pointSize}.filter{$0>0}.sorted()
    let bodySize=sizes.isEmpty ? normal*0.8 : sizes[sizes.count/2]
    let regions=figureRegions(lines,width,normal)
    var groups = [Block]()
    // Associate only adjacent baselines in the same column. Keep standalone formulae and identifiers intact.
    for line in lines.sorted(by: { $0.r.midY > $1.r.midY }) {
        let t = line.text, b = line.r
        if matches(t,#"^\d{1,3}(?:H|C|F|P)\s*NMR\s*\(\s*\d+(?:\.\d+)?\s*MHz\b"#) ||
           matches(t,#"^(?:[A-Z][A-Za-z0-9-]+\s+)?(?:\d+[.]\d+\s+){4,}"#) {continue}
        // A final line can consist entirely of a measured value. Require a
        // matching body baseline and an unfinished sentence in the same column.
        if !line.ocr && t.count<52 && matches(t,#"^[±−+–-]?\s*\d[\d.,\s±−+–-]*(?:[a-zA-ZµμΩ°%⁰¹²³⁴⁵⁶⁷⁸⁹⁻−–-][\dA-Za-zµμΩ°%⁰¹²³⁴⁵⁶⁷⁸⁹⁻−–\s-]*)[).,;:]$"#),
           let i=groups.indices.reversed().first(where:{j in
                let g=groups[j],last=g.lines.last!,step=last.r.midY-b.midY,em=last.pointSize
                return !g.label && !g.heading && !last.reservedTail && last.r.width>width*0.26 &&
                    last.r.width>g.r.width*0.84 && abs(g.r.minX-b.minX)<em*0.45 &&
                    step>em*0.84 && step<em*1.66 && abs(em-line.pointSize)<em*0.13 &&
                    !matches(g.text,#"[.:!?]$"#) && matches(g.text,#"[a-z]{4,}"#)
           }) {
            groups[i].lines.append(line)
            groups[i].r=groups[i].r.union(b)
            groups[i].text+=" "+t
            continue
        }
        guard (matches(t,"[A-Za-z]{3,}") || t.contains("[[C") || t.contains("[[M")), !matches(t,"(?i)^(https?://|doi:|www\\.)|^[^ ]+@[^ ]+$") else { continue }
        if !t.contains("[[C") && matches(t, "[=∑∫√]|[−+].*\\)|^[ηαβγ]") && !matches(t,"[a-z]{4,}.*[a-z]{3,}") { continue }
        let section=matches(t,#"^(?:\d{1,2}\.?\s+)?(?:INTRODUCTION|ABSTRACT|SUMMARY|CONTEXT & SCALE|BACKGROUND|METHODS|MATERIALS AND METHODS|RESULTS(?: AND DISCUSSION)?|DISCUSSION|CONCLUSIONS?|EXPERIMENTAL SECTION|ACKNOWLEDG[E]?MENTS?|SUPPORTING INFORMATION)$"#)
        if !section && matches(t, "^[A-Z0-9.,+:()–− /-]+$") && t.count < 14 {
            if !line.inFigure && !line.ocr && matches(t,#"^[A-Z]{2,9}$"#),
               let i=groups.indices.reversed().first(where:{j in
                   let g=groups[j],last=g.lines.last!
                   let dy=last.r.midY-b.midY
                   return (g.heading || last.sourceBold) && !g.label && abs(last.r.minX-b.minX)<1.8 &&
                       abs(last.pointSize-line.pointSize)<0.35 && dy>line.pointSize*0.85 && dy<line.pointSize*1.55 &&
                       !matches(g.text,#"[.!?]$"#)
               }) {
                groups[i].text+=" "+t;groups[i].lines.append(line);groups[i].r=groups[i].r.union(b);groups[i].heading=true
            }
            continue
        }
        if matches(t,#"(?i)[a-z0-9._-]+@[a-z0-9.-]+\.[a-z]{2,}\b"#) || t.contains("https://") { continue }
        if !section && matches(t,"^[A-Z0-9:+ .–/-]+$") && matches(t,"[0-9]") {continue}
        if matches(t,"^(?:[0-9α-ω]*[a-z]{1,3}[A-Z]{2,3}|nidkBT) *,?$") {continue}
        if t.count<6 && ["and","with","for","where"].contains(t.lowercased()) {continue}
        if matches(t,"^[^ ]{1,13} *,? +\\([0-9]+\\)$|^[A-Za-z]{1,6}[/=]") && t.count<20 {continue}
        if matches(t,"^[A-Za-z0-9:+–-]+$") && matches(t,"[0-9]") && !matches(t,"[a-z]{5,}") {continue}
        let figure = regions.contains(where: { $0.contains(CGPoint(x:b.midX,y:b.midY)) })
        let nearbyTicks = (t.count<=25 && b.width < width*0.21 && b.height < normal*0.9 && !headingText(t)) && lines.lazy.filter {
            $0.r.intersects(b.insetBy(dx:-normal*4,dy:-normal*3)) &&
            ($0.vertical || matches($0.text,"^[−–+0-9. ]+$"))
        }.prefix(3).count >= 3
        let label = !publicationLine(t) && (line.inFigure || line.ocr || line.vertical || ((figure || nearbyTicks) && (t.count<34 || (t.count<58 && b.height<normal*0.95)) && t != "Article" && !headingText(t)))
        if !label && line.lead.isEmpty && b.width<width*0.36 && !publicationLine(t) && b.height < 1.18*normal && matches(t,"[A-Z][a-z]+.*[A-Z][a-z]+") &&
            !matches(t,"\\b[a-z]{3,}\\b") && !headingText(t) { continue }
        let heading = !label && (section || line.lead==t || isHeading(line,bodySize:bodySize,width:width))
        if label && !images {continue}
        var joined = false
        if line.lead.isEmpty && !publicationLine(t) && !label && (!matches(t,captionStart) || matches(t,#"^Fig(?:ure|[.]) +[0-9]+[A-Z][.] "#)) && !matches(t,tableStart) && !matches(t,#"^(?:[•●▪]|ABSTRACT$)"#) {
            for i in groups.indices.reversed() {
                let g = groups[i], prev = g.lines.last!.r
                if g.label || g.lines.last!.reservedTail || g.heading != heading || publicationLine(g.text) { continue }
                let step = prev.midY - b.midY
                let previousSize=g.lines.last!.pointSize
                let sameFont=line.pointSize>0 && abs(line.pointSize-previousSize)<line.pointSize*0.09
                let h=sameFont ? max(line.pointSize,min(max(prev.height,b.height),line.pointSize*1.35)) : max(prev.height,b.height)
                let hanging=g.lines.count==1 && matches(g.text,#"^[•●▪]"#) && b.minX>prev.minX && b.minX-prev.minX<h*2.1
                let wrapped=isWrappedWord(t) && sameFont
                guard step > h*(sameFont ? 0.54 : 0.66), step < h*1.52, min(prev.height,b.height)>h*0.75 || sameFont,
                      hanging || abs(g.r.minX-b.minX) < max(4,h*0.55) || (g.lines.count == 1 && (prev.minX-b.minX < h*2.4 || (wrapped && prev.maxX>b.maxX-h && prev.minX-b.minX<width*0.2)) && prev.minX > b.minX),
                      prev.width > width*0.18 || heading, prev.width >= g.r.width*0.79 || wrapped,
                      g.text.count+t.count < 3960 || (wrapped && g.text.count+t.count<4200) else { continue }
                if g.text.count>1440 && !wrapped && matches(g.text,#"[.?!](?:\[\[C\d+\]\])?$"#) && t.first?.isUppercase==true && !caption(g) {continue}
                groups[i].lines.append(line)
                groups[i].r = g.r.union(b)
                groups[i].text=appendRow(g.text,t)
                groups[i].label = false
                joined = true
                break
            }
        }
        if !joined { groups.append(Block(lines:[line],r:b,text:t,label:label,heading:heading)) }
    }
    // Read down a column instead of alternating the two columns in each request.
    let kept=groups.filter { (images || !$0.label) && !byline($0.text) }
    let columns=prose.filter{$0.r.minX>=width*0.46 && $0.r.width>=width*0.25}.count>=2 &&
                prose.filter{$0.r.maxX<width*0.54 && $0.r.width>=width*0.25}.count>=2
    if !columns {return kept}
    var ordered=[Block](),right=[Block]()
    for g in kept {
        if g.r.width>width*0.57 {ordered+=right;right.removeAll()}
        if g.r.minX>=width*0.48 {right.append(g)} else {ordered.append(g)}
    }
    return ordered+right
}

func raster(_ page: CGPDFPage, _ size: CGSize) throws -> CGContext {
    let scale = min(4.0, 4200 / max(size.width,size.height))
    let w = Int(ceil(size.width*scale)), h = Int(ceil(size.height*scale))
    guard let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {
        throw Failure("无法渲染页面")
    }
    c.scaleBy(x:CGFloat(w)/size.width,y:CGFloat(h)/size.height)
    c.setFillColor(gray:1,alpha:1)
    c.fill(CGRect(origin:.zero,size:size))
    paintOriginal(page, size, c)
    return c
}
func paintOriginal(_ p: CGPDFPage, _ size: CGSize, _ c: CGContext) {
    let target = CGRect(origin:.zero,size:size)
    c.saveGState()
    c.clip(to:target)
    c.concatenate(p.getDrawingTransform(.cropBox, rect:target, rotate:0,preserveAspectRatio:true))
    c.drawPDFPage(p)
    c.restoreGState()
}
struct Layout {
    var rows:[CTLine]
    var step:CGFloat
    var font:CGFloat
    var inset:CGFloat
    var spans:[CGRect]
    var output:String
    var dark:Bool
}
// Sample the local paper colour, avoiding ink specks and chart grid lines.
func backdrop(_ ctx:CGContext,_ r:CGRect,_ size:CGSize) -> CGColor {
    guard let data=ctx.data else {return CGColor(gray:1,alpha:1)}
    let bytes=data.assumingMemoryBound(to:UInt8.self)
    var samples=[[UInt8]](repeating:[],count:3)
    for k in 0...18 {
        let t=CGFloat(k)/18
        for p in [CGPoint(x:r.minX+r.width*t,y:r.minY+0.14),CGPoint(x:r.minX+r.width*t,y:r.maxY-0.14),
                  CGPoint(x:r.minX+0.1,y:r.minY+r.height*t),CGPoint(x:r.maxX-0.1,y:r.minY+r.height*t)] {
            let x=max(0,min(ctx.width-1,Int(p.x*CGFloat(ctx.width)/size.width)))
            let y=max(0,min(ctx.height-1,Int((size.height-p.y)*CGFloat(ctx.height)/size.height)))
            let off=y*ctx.bytesPerRow+x*4
            for c in 0...2 {samples[c].append(bytes[off+c])}
        }
    }
    let v=samples.map{CGFloat($0.sorted()[$0.count/2])/255}
    return CGColor(red:v[0],green:v[1],blue:v[2],alpha:1)
}
func layout(_ block:Block, _ text:String, lightInk:Bool, growth:CGFloat=1, column:CaptionMetrics?=nil, legend:Bool=false) -> Layout? {
    let rect=block.r, vertical=block.lines[0].vertical
    let w=vertical ? rect.height : rect.width, h=vertical ? rect.width : rect.height
    let lineHeight=h/CGFloat(block.lines.count)
    let spans=contour(block)
    let indent=block.lines[0].r.minX-rect.minX
    let inset=block.lines.count>1 && indent>lineHeight*0.7 ? min(indent,0.25*w) : 0
    let name=block.heading ? "PingFangSC-Semibold" : "PingFangSC-Regular"
    let clean=text.replacingOccurrences(of:"\\s+",with:" ",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
    guard !clean.isEmpty,clean.utf16.count < 10000 else {return nil}
    let sizes=block.lines.map{$0.pointSize}.filter{$0>0}.sorted()
    let sourceSize=sizes.isEmpty ? nil : sizes[sizes.count/2]
    let cap=block.label || block.heading ? 42 : min(42,(sourceSize ?? 42)*1.03)
    let ideal=column?.font ?? min(cap,lineHeight * (block.heading ? 0.88 : (block.label ? 0.82 : 0.80)))*growth
    let floor=min(ideal,max(block.label ? 3.8 : 5.0,ideal*0.59))
    let color:NSColor=lightInk ? .white : NSColor(white:0.08,alpha:1)
    var low=floor,high=ideal,best:Layout?
    let isLegend=legend || column != nil || caption(block)
    let stacked=isLegend && clean.contains("（A）") && clean.contains("（B）") && block.lines.count>=3
    let prefix=matches(block.text,#"(?i)^(?:fig(?:ure)?[. ]+|table\s+)\s*[s0-9]"#)
        ? (clean as NSString).range(of:#"^(?:图|表)\s*[Ss]?\d+[a-zA-Z]?(?=$|[\s|｜.。:：、])"#,options:.regularExpression)
        : NSRange(location:NSNotFound,length:0)
    for attempt in 0..<9 {
        let size=attempt==0 ? ideal : (attempt==1 ? floor : (low+high)/2)
        let attrs=NSMutableAttributedString(string:clean,attributes:[.font:CTFontCreateWithName(name as CFString,size,nil),.foregroundColor:color])
        if prefix.location==0 && prefix.length<=12 {
            attrs.addAttribute(.font,value:CTFontCreateWithName("PingFangSC-Semibold" as CFString,size,nil),range:prefix)
        }
        if block.boldPrefix>0 && block.boldPrefix<=attrs.length {
            attrs.addAttribute(.font,value:CTFontCreateWithName("PingFangSC-Semibold" as CFString,size,nil),range:NSRange(location:0,length:block.boldPrefix))
        }
        if clean.contains("[[M") || clean.contains("[[C") {substituteFormulas(attrs,size,color)}
        let panelStarts=isLegend ? panelAnchors(attrs.string) : []
        let stackedStarts=stacked ? stackedAnchors(attrs.string) : []
        let setter=CTTypesetterCreateWithAttributedString(attrs)
        var offset=0,rows=[CTLine](),fits=true
        while offset<attrs.length {
            if !spans.isEmpty && rows.count>=spans.count {fits=false;break}
            let available=spans.isEmpty ? w-(offset==0 ? inset : 0) : spans[rows.count].width
            var n=CTTypesetterSuggestLineBreak(setter,offset,Double(available))
            // Avoid a single orphan glyph, closing punctuation or a short unit on the last line.
            let left=attrs.length-offset-n
            if !block.label && n>12 && left>0 && left<=3 {
                let reduced=CTTypesetterSuggestLineBreak(setter,offset,Double(available-size*2.5))
                if reduced>0 && reduced<n {n=reduced}
            }
            if let start=panelStarts.first(where:{$0>offset && $0<offset+n && offset+n<=$0+2}) {
                n=start-offset
            }
            if let start=stackedStarts.first(where:{$0>offset && $0<offset+n}) {n=start-offset}
            n=anchoredLength(attrs,offset,n)
            if n==0 || CGFloat(rows.count+1)*size*(block.lines.count==1 ? 1.09 : 1.19)>h || (block.label && !rows.isEmpty) {
                fits=false;break
            }
            let row=CTTypesetterCreateLine(setter,CFRangeMake(offset,n))
            let used=CGFloat(CTLineGetTypographicBounds(row,nil,nil,nil))-CTLineGetTrailingWhitespaceWidth(row)
            if used>available+0.12 {fits=false;break}
            rows.append(row)
            offset+=n
        }
        if fits {
            let step=min(column?.step ?? size*1.56,h/CGFloat(rows.count))
            best=Layout(rows:rows,step:step,font:size,inset:inset,spans:spans,output:text,dark:lightInk)
            low=size
            if attempt==0 {break}
        } else {
            high=size
            if attempt==1 {break}
        }
    }
    return best
}
func drawText(_ c: CGContext, _ block: Block, _ result:Layout) {
    let rect=block.r, vertical=block.lines[0].vertical
    c.saveGState()
    defer {c.restoreGState()}
    c.clip(to:rect.insetBy(dx:-0.1,dy:-0.1))
    c.translateBy(x:vertical ? rect.maxX : rect.minX,y:rect.minY)
    if vertical {c.rotate(by:.pi/2)}
    let w=vertical ? rect.height : rect.width,h=vertical ? rect.width : rect.height
    c.textMatrix = .identity
    for (i,row) in result.rows.enumerated() {
        let span=result.spans.isEmpty ? nil : result.spans[i]
        let offset=span?.minX ?? (i==0 ? result.inset : 0)
        let available=span?.width ?? (w-offset)
        let occupied=CGFloat(CTLineGetTypographicBounds(row,nil,nil,nil))-CTLineGetTrailingWhitespaceWidth(row)
        let x=block.label ? max(0,(w-occupied)/2) : (block.text=="Published online:" ? max(0,w-occupied-1) : offset)
        let center=span?.midY ?? (result.rows.count==1 && (block.lines.count==1 || block.heading) ? h/2 : h-result.step*(CGFloat(i)+0.5))
        var painted=row
        if !block.heading && !block.label && i<result.rows.count-1 && occupied>available*0.96 {
            painted=CTLineCreateJustifiedLine(row,1,Double(available)) ?? row
        }
        let point=CGPoint(x:x,y:center-result.font*0.36)
        c.textPosition=point
        CTLineDraw(painted,c)
        paintFormulas(painted,c,point)
    }
}
func run() throws {
    let args = CommandLine.arguments
    guard args.count == 4, let input = PDFDocument(url:URL(fileURLWithPath:args[1])),
          !input.isLocked, input.pageCount > 0 else { throw Failure("PDF 已加密、为空或无法读取") }
    let images = args[3]=="1", total=input.pageCount
    var references=Bibliography()
    let url = URL(fileURLWithPath:args[2])
    guard let pdf = CGContext(url as CFURL, mediaBox:nil, nil) else { throw Failure("无法创建 PDF") }
    var count = 0, labels = 0, ocrErrors = 0, blank = 0, tight = 0
    var protected=0,joined=0,citations=0,dateFallback=0,terms=0,reflowed=0
    func inspect(_ index:Int) throws -> Sheet {
        try autoreleasepool {
            guard let page = input.page(at:index), let src = page.pageRef else { throw Failure("页面读取失败") }
            // Text selections use the original content stream. Neither the
            // source file nor Zotero's separate annotation records are edited.
            page.displaysAnnotations=false
            let box = page.bounds(for:.cropBox)
            let rotated = page.rotation % 360 != 0
            let size = page.rotation % 180 == 0 ? box.size : CGSize(width:box.height,height:box.width)
            guard size.width > 0 && size.height > 0 else { throw Failure("页面尺寸异常") }
            if rotated && !images { throw Failure("第 \(index+1) 页有旋转标记，请开启图片翻译以使用 OCR") }
            let ink=InlineInk(src,size)
            var lines = rotated ? [] : nativeLines(page,box,ink)
            if publisherTerms(lines,index==total-1) {
                terms+=1
                return Sheet(src,size,[],0,nil)
            }
            let rawLines=lines
            let equations=EquationMask(rawLines,size)
            lines.removeAll(where:equations.contains)
            lines=lines.compactMap { line in
                guard publicationLine(line.text),matches(line.text,#"(?i)\bx{2}\s+x{2}"#) else {return line}
                if let real=ink.date(line,rawLines) {return real}
                dateFallback+=1
                guard let label=line.dateLabel else {return nil}
                var part=line
                part.r=label
                part.r.size.width+=min(3.5,label.height*0.36)
                part.text="Published online:"
                return part
            }
            var canvas:CGContext?
            // Check native text first. Pure reference pages need neither OCR nor rasterization.
            var next=references
            let native=next.filter(withoutNotices(lines,size),size:size)
            if images && !(native.skipped>0 && native.lines.isEmpty && !lines.isEmpty) {
                if let existing=ink.canvas {canvas=existing} else {canvas=try raster(src,size)}
                if let snap=canvas?.makeImage() {
                    do {
                        let found=try recognize(snap,size,excluding:rawLines)
                        if publisherTerms(found,index==total-1) {
                            terms+=1
                            return Sheet(src,size,[],0,nil)
                        }
                        lines += found.filter{!equations.contains($0)}
                    }
                    catch { ocrErrors += 1 }
                }
                next=references
            }
            let filtered = canvas == nil ? native : next.filter(withoutNotices(lines,size),size:size)
            references=next
            let items = pageBlocks(filtered.lines,size,images:images)
            if items.isEmpty && filtered.skipped==0 { blank += 1 }
            return Sheet(src,size,items,filtered.skipped,canvas ?? ink.canvas)
        }
    }
    var current=try inspect(0)
    for index in 0..<total {
        let next=index+1<total ? try inspect(index+1) : nil
        try autoreleasepool {
            let src=current.src,size=current.size,items=current.items
            var canvas=current.canvas
            let stats=try translatePage(current,next,index,total)
            protected+=stats.0
            joined+=stats.1
            var area = CGRect(x:0,y:0,width:size.width*2,height:size.height)
            let pageData = Data(bytes:&area,count:MemoryLayout<CGRect>.size)
            pdf.beginPDFPage([kCGPDFContextMediaBox as String:pageData] as CFDictionary)
            paintOriginal(src,size,pdf)
            pdf.saveGState()
            pdf.translateBy(x:size.width,y:0)
            var changed = [(Block,Layout)]()
            for (i,item) in items.enumerated() {
                guard let translated=current.outputs[i], !translated.keep else {continue}
                var b=item
                b.boldPrefix=translated.bold
                let v=translated.value
                if canvas==nil {canvas=try raster(src,size)}
                guard let canvas=canvas else {throw Failure("页面渲染失败")}
                let paper=backdrop(canvas,b.lines.first!.r,size)
                let rgb=paper.components ?? [1,1,1]
                let dark=rgb[0]*0.299+rgb[1]*0.587+rgb[2]*0.114<0.48
                guard let fit=layout(b,v,lightInk:dark,column:translated.column) else {tight+=1;continue}
                citations+=referenceIDs(v).count
                changed.append((b,fit))
                if b.label { labels += 1 }
                canvas.setFillColor(paper)
                for (k,l) in b.lines.enumerated() {
                    // Glyph boxes can omit anti-aliased edges and the line-end
                    // hyphen. Expand inside the row, stopping at nearby text.
                    let pad:CGFloat=l.ocr ? 0.6 : (b.label || l.reservedTail ? 0.12:min(0.68,l.pointSize*0.066))
                    var rect=l.r.insetBy(dx:-pad,dy:-pad)
                    let end=l.r.maxX
                    let discretionary=k+1<b.lines.count && isWrappedWord(b.lines[k+1].text)
                    if discretionary && !b.label && !l.reservedTail {
                        rect.size.width+=l.pointSize*0.44
                    }
                    if !b.label && !l.vertical {
                        for other in items where other.r.minX>=end && other.r.minX<rect.maxX+0.3 &&
                            other.r.minY<l.r.maxY && other.r.maxY>l.r.minY {
                            rect.size.width=min(rect.width,max(l.r.width,other.r.minX-rect.minX-0.13))
                        }
                    }
                    canvas.fill(rect)
                }
            }
            reflowed+=rebalance(&changed,size)
            count += changed.count
            if changed.isEmpty { paintOriginal(src,size,pdf) }
            else {
                guard let bg = canvas?.makeImage() else { throw Failure("页面背景生成失败") }
                pdf.draw(bg,in:CGRect(origin:.zero,size:size))
                for (b,v) in changed { drawText(pdf,b,v) }
            }
            pdf.restoreGState()
            pdf.endPDFPage()
        }
        if let next=next {current=next}
    }
    pdf.closePDF()
    if count == 0 && ocrErrors > 0 { throw Failure("系统 OCR 不可用，且未找到可替换的文本层") }
    guard count > 0 else { throw Failure(images ? "没有取得可替换的译文，请检查接口和源文件" : "没有取得可替换的译文，扫描件请打开图片翻译") }
    guard let check = CGPDFDocument(url as CFURL), check.numberOfPages == total else { throw Failure("生成的 PDF 校验失败") }
    try send(["reflowed":reflowed,"terms":terms,"citations":citations,"dateFallback":dateFallback,"done":count,"labels":labels,"total":total,"ocrErrors":ocrErrors,"blank":blank,"tight":tight,"refPages":references.pages,"protected":protected,"joined":joined])
}
@main struct ParallelPDF {static func main() {do { try run() } catch { try? send(["error":(error as? Failure)?.message ?? "处理 PDF 失败"]); exit(1) }}}
