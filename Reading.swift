import AppKit
import PDFKit
import Vision

// A reference belongs to an occurrence in a sentence, never to the spelling of
// the preceding word. Two occurrences of the same number get different tags.
let referenceToken=try! NSRegularExpression(pattern:#"\[\[C\d+\]\]"#)
let referenceDigits=try! NSRegularExpression(pattern:#"(?<!\d)\d{1,4}(?:\s*[,，–−—-]\s*\d{1,4})*(?!\d)"#)
func referenceIDs(_ text:String) -> [String] {
    let ns=text as NSString
    return referenceToken.matches(in:text,range:NSRange(location:0,length:ns.length)).map{ns.substring(with:$0.range)}
}
func referenceStem(_ s:String) -> Bool {
    let t=s.trimmingCharacters(in:.whitespaces)
    if t.isEmpty {return true} // Only retained if attached to a preceding line piece.
    if matches(t,#"(?:[α-ω]|\b(?:cm|mm|nm|μm|m|s|min|mol|g|kg|eV|V|W|sp|d|p|log|sin|cos|exp|CO|H|O|N|C|Fe|Si|Ti|Al|CH|NH|PO|SO|Zn|In|Sn|Mo|Li|Ca|Na|K|Cu|Ag|Pb|Cd|Cl|F|Br|Mg|Au)|[\d=+\-−])$"#) {return false}
    return matches(t,#"(?:[.,:;!?)\]”’]|[A-Za-z]{2,})$"#)
}
func encodeScientificRuns(_ text:String,_ source:NSAttributedString,_ range:NSRange,_ size:CGFloat,_ page:PDFPage) -> String {
    let raw=text as NSString
    var small=IndexSet()
    source.enumerateAttribute(.font,in:range) { value,run,_ in
        guard let f=value as? NSFont, f.pointSize<size*0.84, f.pointSize>size*0.35 else {return}
        small.insert(integersIn:(run.location-range.location)..<(NSMaxRange(run)-range.location))
    }
    guard !small.isEmpty else {return text}
    let output=NSMutableString(string:text)
    var changes=[(NSRange,String)]()
    for m in referenceDigits.matches(in:text,range:NSRange(location:0,length:raw.length)) {
        let r=m.range
        guard small.contains(r.location),small.contains(NSMaxRange(r)-1) else {continue}
        let prefix=raw.substring(to:r.location),digits=raw.substring(with:r)
        let suffix=raw.substring(from:NSMaxRange(r))
        // Some subset fonts encode the superscript minus as percent. Require
        // a raised, reduced-size run immediately following a physical unit.
        if matches(prefix,#"(?:\b(?:[kcmnμµu]?m(?:ol)?|[μm]?[gLl]|min|s|eV|Hz|K|h|A|V|Pa))\s*%$"#),
           small.contains(r.location-1),matches(digits,#"^[1-9]\d?$"#) {
            changes.append((NSRange(location:r.location-1,length:1),"−"))
            continue
        }
        guard referenceStem(prefix), !matches(suffix,#"^(?:[a-zA-Z0-9⁺⁻+−]|[-–]\d)"#),
              !matches(prefix,#"(?i)^(?:\d*(?:department|university|college|institute) |https?:|doi:)"#) else {continue}
        if matches(suffix,#"^\s*(?:H|C|N|P|Si|F)\s*(?:NMR|spectr)"#) {continue}
        if r.location>0 {
            let pos=range.location+r.location
            if let upper=page.selection(for:NSRange(location:pos,length:1)),
               let main=page.selection(for:NSRange(location:pos-1,length:1)),
               Notation.book.raised(page,upper.bounds(for:page),main.bounds(for:page),em:size)==false { continue }
        }
        let number=digits.filter{!$0.isWhitespace}
        if number.first=="0" {continue}
        changes.append((r,Notation.book.cite(number)))
    }
    for (r,s) in changes.sorted(by:{$0.0.location>$1.0.location}) {output.replaceCharacters(in:r,with:s)}
    return output as String
}

// PDFKit can put a superscript in its own selection or at the beginning of
// the following selection. Reattach only on the same baseline and column.
func restoreReferences(_ rows:[Line]) -> [Line] {
    var lines=rows, removed=Set<Int>()
    let order=lines.indices.sorted{lines[$0].r.minX<lines[$1].r.minX}
    for j in order {
        let right=lines[j],b=right.r
        let separate=matches(right.text,#"^\d{1,4}(?:[,–−—-]\d{1,4})*$"#)
        let leading=right.text.hasPrefix("[[C")
        guard separate || leading else {continue}
        let candidates=order.filter { i in
            let l=lines[i],a=l.r,em=l.pointSize
            if i==j || removed.contains(i) || em<4 || !referenceStem(l.text) {return false}
            let gap=b.minX-a.maxX, rise=b.midY-a.midY
            guard gap >= -em*0.35, gap<em*0.52 else {return false}
            return separate ? right.pointSize<em*0.85 && rise>em*0.11 && rise<em*0.75 : abs(rise)<em*0.34
        }
        guard let i=candidates.min(by:{abs(lines[$0].r.maxX-b.minX)<abs(lines[$1].r.maxX-b.minX)}) else {continue}
        lines[i].text += separate ? Notation.book.cite(right.text) : right.text
        lines[i].r=lines[i].r.union(b)
        lines[i].scriptForms.merge(right.scriptForms){a,_ in a}
        removed.insert(j)
    }
    return lines.indices.compactMap{removed.contains($0) ? nil : lines[$0]}
}

// Keep a citation with the preceding grapheme (and closing punctuation).
// Core Text may otherwise break just before an object replacement character.
func anchoredLength(_ text:NSAttributedString,_ offset:Int,_ length:Int) -> Int {
    let ns=text.string as NSString
    var end=offset+length
    while end>offset && end<ns.length && text.attribute(citationAttribute,at:end,effectiveRange:nil) != nil {
        repeat {
            let r=ns.rangeOfComposedCharacterSequence(at:end-1)
            end=r.location
            if !matches(ns.substring(with:r),#"^[\s，、。.,;:：;！？?!）)\]》”’]+$"#) {break}
        } while end>offset
        if end>offset && end<ns.length && matches(ns.substring(with:NSRange(location:end,length:1)),#"[a-zA-Z0-9]"#) {
            while end>offset && matches(ns.substring(with:NSRange(location:end-1,length:1)),#"[a-zA-Z0-9]"#) {end-=1}
        }
    }
    return max(0,end-offset)
}

// For paragraphs flowing around a figure, stay within each original line's
// horizontal span. Use original baselines so the narrow-to-wide change stays
// at the figure boundary even if the target language is considerably shorter.
func contour(_ b:Block) -> [CGRect] {
    if caption(b) && b.text.contains("(A)") && b.text.contains("(B)") {return []}
    if b.lines.last?.reservedTail==true {
        return b.lines.map{$0.r.offsetBy(dx:-b.r.minX,dy:-b.r.minY)}
    }
    guard b.lines.count>=4, !b.label, !b.heading, !b.lines[0].vertical else {return []}
    let widths=b.lines.dropLast().map{$0.r.width}
    guard widths.filter({$0<b.r.width*0.79}).count>=2,
          widths.contains(where:{$0>b.r.width*0.9}) else {return []}
    return b.lines.map{$0.r.offsetBy(dx:-b.r.minX,dy:-b.r.minY)}
}

// PDFKit may omit an entire embedded symbol font while reporting a clean
// English text run. Inspect only narrow gaps on prose baselines. Save the
// original ink with a run delegate before masking the paragraph.
final class InlineInk {
    let source:CGPDFPage
    let size:CGSize
    var canvas:CGContext?
    var snapshot:CGImage?
    init(_ source:CGPDFPage,_ size:CGSize) {self.source=source;self.size=size}
    func crop(_ box:CGRect) -> CGImage? {
        if canvas==nil {canvas=try? raster(source,size)}
        if snapshot==nil {snapshot=canvas?.makeImage()}
        guard let image=snapshot else {return nil}
        let sx=CGFloat(image.width)/size.width,sy=CGFloat(image.height)/size.height
        let pixels=CGRect(x:box.minX*sx,y:(size.height-box.maxY)*sy,width:box.width*sx,height:box.height*sy)
        return image.cropping(to:pixels.integral)
    }
    func token(_ box:CGRect,_ em:CGFloat) -> String? {
        guard em>3, box.minX>=0, box.maxX<=size.width, box.width>em*0.45,
              let cut=crop(box) else {return nil}
        let w=cut.width,h=cut.height
        guard w>=4,h>4,let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {return nil}
        ctx.draw(cut,in:CGRect(x:0,y:0,width:w,height:h))
        guard let data=ctx.data else {return nil}
        let bytes=data.assumingMemoryBound(to:UInt8.self)
        var count=0,top=h,bottom=0,start=w,end=0
        for y in 1..<(h-1) {
            for x in 1..<(w-1) {
                let j=y*ctx.bytesPerRow+x*4
                if max(bytes[j],bytes[j+1],bytes[j+2])<165 {
                    count+=1; start=min(start,x);end=max(end,x);top=min(top,y);bottom=max(bottom,y)
                }
            }
        }
        guard count>=max(5,w*h/55),count<w*h/2,end-start>w/5,bottom-top>=h/4,let copy=ctx.makeImage() else {return nil}
        return Notation.book.fragment(copy,width:box.width/em,height:box.height/em)
    }
    func fill(_ input:[Line]) -> [Line] {
        var lines=input,removed=Set<Int>()
        let order=input.indices.sorted{input[$0].r.minX<input[$1].r.minX}
        for (pos,i) in order.enumerated() {
            if removed.contains(i) {continue}
            var left=lines[i]
            let em=left.pointSize
            if em<5 || em>24 || left.vertical || left.r.height>em*1.8 || !matches(left.text,#"[A-Za-z]{2,}"#) {continue}
            for j in order.dropFirst(pos+1) {
                let a=left.r,b=lines[j].r,gap=b.minX-a.maxX
                if gap>em*7 {break}
                guard !removed.contains(j),gap>em*0.49,
                      abs(a.midY-b.midY)<em*0.18,abs(lines[j].pointSize-em)<em*0.15,
                      a.height<em*1.75,b.height<em*1.75,!lines[j].vertical else {continue}
                let tail=lines[j].text
                guard gap<em*2.35 || (left.text.hasSuffix("(") && tail.hasPrefix(")")) || (tail.count<=2 && matches(tail,#"^[,.;:)]"#)),
                      left.text.count+tail.count>8 || matches(tail,#"^[.,;:]"#),
                      !(a.maxX<size.width*0.50 && b.minX>size.width*0.50 && a.width>size.width*0.18 && b.width>size.width*0.18) else {continue}
                if input.contains(where:{$0.r.midX>a.maxX && $0.r.midX<b.minX && abs($0.r.midY-a.midY)<em*0.52}) {continue}
                let rect=CGRect(x:a.maxX+0.08,y:a.midY-em*0.62,width:gap-0.16,height:em*1.24)
                guard let tag=token(rect,em) else {continue}
                left.text+=" "+tag+(matches(tail,#"^[.,;:)]"#) ? "" : " ")+tail
                left.r=a.union(b).union(rect)
                left.scriptForms.merge(lines[j].scriptForms){a,_ in a}
                removed.insert(j)
            }
            // A wrapped line may begin with an omitted variable followed by
            // a conjunction. Bound the search by the adjacent line's margin.
            if matches(left.text,#"^(and|or|is|are)\s+\[\[M"#),
               let x=input.filter({line in
                   let dy=left.r.midY-line.r.midY,dx=left.r.minX-line.r.minX
                   return dy>em*0.85 && dy<em*1.75 && dx>em*0.65 && dx<em*2.5
               }).map({$0.r.minX}).max() {
                let rect=CGRect(x:x,y:left.r.midY-em*0.62,width:left.r.minX-x-0.1,height:em*1.24)
                if let tag=token(rect,em) {left.text=tag+" "+left.text;left.r=left.r.union(rect)}
            }
            lines[i]=left
        }
        return lines.indices.compactMap{removed.contains($0) ? nil : lines[$0]}
    }
    // Only OCR the printed date when the text layer contains a placeholder.
    // A failed or uncertain read leaves the entire original line untouched.
    func date(_ line:Line,_ rows:[Line]) -> Line? {
        let box=line.r
        let next=rows.filter{$0.r.minX>box.maxX && abs($0.r.midY-box.midY)<box.height}.map{$0.r.minX}.min() ?? size.width
        let end=min(next-1,box.maxX+box.height*3.8)
        let target=CGRect(x:box.minX-1,y:box.minY-2,width:end-box.minX+1,height:box.height+4)
        guard let image=crop(target) else {return nil}
        let req=VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages=["en-US"]
        req.usesLanguageCorrection=false
        do {try VNImageRequestHandler(cgImage:image).perform([req])} catch {return nil}
        let parts=(req.results ?? []).sorted{$0.boundingBox.minX<$1.boundingBox.minX}.compactMap{$0.topCandidates(1).first}
        let combined=parts.filter{$0.confidence>0.64}.map{$0.string}.joined(separator:" ")
        guard let result=localizedPublication(combined),matches(result,#"^在线发表：[12]\d{3}年\d{1,2}月\d{1,2}日$"#) else {return nil}
        var updated=line
        updated.r.size.width=end-box.minX
        updated.text=combined
        return updated
    }
}

func byline(_ text:String) -> Bool {
    let names=text.replacingOccurrences(of:#"\[\[[CM]\d+\]\]|[\d,*†‡◆§&✉]+"#,with:" ",options:.regularExpression)
    let parts=names.split(whereSeparator:{$0.isWhitespace})
    let initials=parts.filter{$0.first?.isUppercase==true}.count
    return parts.count>=4 && initials*5>=parts.count*4 &&
        (referenceIDs(text).count>=2 || text.contains("◆") || text.contains("*,") || text.contains("✉"))
}

// Distorted math glyphs can survive as isolated punctuation in subset fonts.
// Preserve the printed expression, including its own baseline and scripts.
private let damagedMath=try! NSRegularExpression(pattern:#"(?:\d+(?:[.]\d+)?\s+\)\s+sq%1\b|\d+\s+\(\s+\d+\s+(?:ml|µl|mL)\b|\(\+\)|(?<!\S),(?:\([1-9]\)|[a-z]{1,4}/,[a-z]{1,4})|\([-−]\d[α-ω]\)|[α-ωA-Za-z]\s*=\s*[A-Za-z]\s+\(\s+[A-Za-z][^,;\n]{1,34}(?=,))"#)
func preserveMathInk(_ value:String,_ source:NSAttributedString?,_ range:NSRange,_ page:PDFPage,_ box:CGRect,_ em:CGFloat,_ ink:InlineInk) -> String {
    guard em>4,let source=source,range.location != NSNotFound,NSMaxRange(range)<=source.length,
          value.contains("sq%1") || value.contains(" ( ") || value.contains("(+") || value.contains(" ,") || value.contains("(-") || value.contains("(−") || value.contains(" = ") else {return value}
    let plain=value as NSString,raw=source.string as NSString
    let output=NSMutableString(string:value)
    var from=range.location,edits=[(NSRange,String)]()
    for match in damagedMath.matches(in:value,range:NSRange(location:0,length:plain.length)) {
        let pattern=plain.substring(with:match.range)
        let r=raw.range(of:pattern,options:.literal,range:NSRange(location:from,length:NSMaxRange(range)-from))
        guard r.location != NSNotFound,let sub=page.selection(for:r),sub.string==pattern else {continue}
        from=NSMaxRange(r)
        let rect=sub.bounds(for:page).offsetBy(dx:-box.minX,dy:-box.minY)
        guard rect.width<em*18,rect.height<em*1.8,let tag=ink.token(rect,em) else {continue}
        edits.append((match.range,tag))
    }
    for (r,tag) in edits.reversed(){output.replaceCharacters(in:r,with:tag)}
    return output as String
}

// Reject batches that moved all citations to the end or a different sentence.
// Compare sentence indices only when both versions have unambiguous boundaries.
func anchoredReferences(_ input:String,_ output:String) -> Bool {
    let keys=referenceIDs(input)
    guard keys==referenceIDs(output) else {return false}
    if keys.isEmpty {return true}
    if output.hasPrefix("[[C") && !input.hasPrefix("[[C") {return false}
    let pile=#"\[\[C\d+\]\][，、。.,;；\s]*\[\[C\d+\]\]"#
    if matches(output,pile) && !matches(input,pile) {return false}
    if !matches(output,#"[\x{4e00}-\x{9fff}]"#) {return true}
    let source=input.replacingOccurrences(of:#"(?i)\b(?:figs?|eqs?|ref[s]?|dr|prof|al|e\.g|i\.e|no|vs)\."#,with:"",options:.regularExpression)
    func indices(_ text:String,_ boundary:String) -> [[String]] {
        let parts=text.replacingOccurrences(of:boundary,with:"$1\n",options:.regularExpression)
        return parts.split(separator:"\n").map{referenceIDs(String($0))}
    }
    let a=indices(source,#"([.!?](?:\[\[C\d+\]\])*)\s+(?=[A-Z])"#)
    let b=indices(output,#"([。！？](?:\[\[C\d+\]\])*)\s*(?=[^\s\[，。！？])"#)
    return a.count<2 || a.count != b.count || a==b
}
