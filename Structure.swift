import AppKit
import PDFKit
import CoreText

let captionStart = #"(?i)^(?:(?:extended data|supplementary) +)?fig(?:ure)?[. ]+S?\d+[a-z]?\s*[|｜.:]\s*"#
let tableStart = #"(?i)^(?:supplementary +)?table +S?\d+\s*[|｜.:]\s*"#
func caption(_ b:Block) -> Bool {matches(b.text,captionStart)}
func tableTitle(_ b:Block) -> Bool {matches(b.text,tableStart)}

func publisherTerms(_ lines:[Line],_ last:Bool) -> Bool {
    let text=lines.sorted{$0.r.maxY>$1.r.maxY}.prefix(100).map{$0.text}.joined(separator:" ")
    if matches(String(text.prefix(220)),#"(?i)\bterms (?:and|&) conditions\b"#) &&
        matches(text,#"(?i)springer nature|journal content|licen[sc]ed use"#) {return true}
    // The distributor sometimes appends a page with a non-Unicode font. Only
    // suppress a terminal sheet with the encoded heading and a broken font map.
    if !last || text.count<300 {return false}
    let lower=text.filter{$0.isLowercase}.count
    return lower*25<text.count && text.filter{$0==";"}.count>20 &&
        (text.contains("G;HIHCCIH") || text.contains("CH4;NINH;F"))
}

func displayMath(_ text:String) -> Bool {
    let t=text.trimmingCharacters(in:.whitespacesAndNewlines)
    if matches(t,#"\bNMR\s*\(\d+\s*MHz|\bJ\s*=\s*\d+[.]\d+\s*Hz"#) {return false}
    if matches(t,#"^[（(]\s*[Ss]?\d{1,3}[a-z]?\s*[）)]$"#) {return true}
    guard matches(t,#"[≈≡≃=∑∫√∂∇∏]|[α-ω].*[\^₀-₉⁰¹²³⁴-⁹]"#) else {return false}
    if matches(t,#"(?i)\b(?:where|when|given|using|for|with|the|and|from|this|calculated|equals|represents)\b"#) {return false}
    return !matches(t,#"[a-z]{4,}.*[a-z]{3,}"#) &&
        matches(t,#"[α-ω∂∇∫√∑∏≈≡≃]|[=].*[*/×+−^]|[=].*\(\d+\)\s*$"#)
}

// Detect formulas before running Vision. PDFKit may return no glyphs at all
// for a display equation, including the equation number.
struct EquationMask {
    var bands=[CGRect]()
    init(_ native:[Line],_ size:CGSize) {
        let w=size.width
        let long=native.filter{!$0.vertical && $0.r.width>w*0.26 && $0.text.count>37}
        let double=long.filter{$0.r.maxX<w*0.54}.count>=3 && long.filter{$0.r.minX>w*0.46}.count>=3
        let widths=double ? [CGRect(x:0,y:0,width:w/2,height:size.height),CGRect(x:w/2,y:0,width:w/2,height:size.height)] :
            [CGRect(origin:.zero,size:size)]
        for column in widths {
            let rows=native.filter{!$0.vertical && column.contains(CGPoint(x:$0.r.midX,y:$0.r.midY)) && $0.r.width<=column.width*1.06}
            for row in rows {
                let r=row.r,em=max(5,row.pointSize)
                let numbered=matches(row.text,#"^\(\s*[Ss]?\d{1,3}[a-z]?\s*\)$"#) && r.midX>column.minX+column.width*0.77
                if displayMath(row.text) && (numbered || row.text.count>4) {
                    let isolated = !rows.contains {other in
                        abs(other.r.midY-r.midY)<em*0.55 && other.r != r &&
                        matches(other.text,#"[a-z]{4,}\s+[a-z]{3,}"#)
                    }
                    if isolated && (numbered || r.midX>column.minX+column.width*0.18) {
                        bands.append(CGRect(x:column.minX,y:r.midY-em*0.83,width:column.width,height:em*1.66))
                    }
                }
                guard matches(row.text,#"(?i)(?:[:：]|(?:equation|expression|formula)(?: below)?[.]?)$"#),
                      row.text.count>=5, r.minX<column.minX+column.width*0.4 else {continue}
                let below=rows.filter{$0.r.maxY<r.minY+em*0.22 && $0.r.width>column.width*0.32 && matches($0.text,#"[a-z]{3,}"#)}
                let lower=below.map{$0.r.maxY}.max() ?? size.height*0.038
                let gap=r.minY-lower
                if gap>em*1.4 && gap<em*11 {
                    bands.append(CGRect(x:column.minX,y:lower+0.3,width:column.width,height:gap-0.6))
                }
            }
        }
    }
    func contains(_ line:Line) -> Bool {
        let r=line.r
        if line.reservedTail {return false}
        if line.ocr && displayMath(line.text) {return true}
        return bands.contains{box in
            let part=box.intersection(r)
            guard !part.isNull else {return false}
            if line.ocr {return part.height>r.height*0.12 && part.width>r.width*0.15}
            return box.contains(CGPoint(x:r.midX,y:r.midY)) && (line.text.count<22 || displayMath(line.text))
        }
    }
}

// Fallback for captions or numbers which otherwise look like separate
// snippets. Do not join a new section, table cell, second caption or column.
func mergeHeadingTails(_ blocks:[Block]) -> [Block] {
    var output=[Block]()
    for b in blocks {
        if var a=output.last, a.heading, !b.heading, !b.label, b.lines.count==1,
           let last=a.lines.last,let first=b.lines.first,
           abs(first.pointSize-last.pointSize)<max(0.4,0.06*last.pointSize),
           abs(a.r.minX-b.r.minX)<3, b.r.width<a.r.width*0.86,
           b.r.midY<last.r.midY, last.r.midY-b.r.midY<last.r.height*1.35,
           !matches(a.text,#"[.!?:]$"#), matches(b.text,#"^[a-z][a-zA-Z /–-]{1,42}$"#) {
            a.lines+=b.lines; a.text=combined(a.text,b.text);a.r=a.r.union(b.r)
            output[output.count-1]=a
        } else {output.append(b)}
    }
    return output
}

func figurePairs(_ sheet:Sheet) -> [Int:(Sheet,Int)] {
    let w=sheet.size.width,items=sheet.items
    var pairs=[Int:(Sheet,Int)](),used=Set<Int>()
    for i in items.indices where caption(items[i]) {
        let b=items[i],a=b.r
        guard a.minX<w*0.30,a.maxX<w*0.55,b.lines.count>=2,!b.label else {continue}
        let em=b.lines.first?.pointSize ?? 0
        guard em>=4 else {continue}
        let eligible=items.indices.filter {j in
            let c=items[j],r=c.r
            return i != j && !used.contains(j) && !c.label && !c.heading && !caption(c) && !tableTitle(c) &&
                r.minX>=w*0.46 && r.minX>a.maxX && r.minX-a.maxX<w*0.14 &&
                abs(r.maxY-a.maxY)<em*0.72 && abs((c.lines.first?.pointSize ?? 0)-em)<em*0.11 &&
                r.width>w*0.19 && r.width<w*0.51 && r.height<a.height*1.65 &&
                (c.text.first?.isLowercase==true || c.text.first?.isNumber==true ||
                 matches(c.text,#"(?:^|[.]\s+)[a-z],\s"#) || !matches(b.text,#"[.?!]$"#))
        }
        if let j=eligible.min(by:{items[$0].r.minX<items[$1].r.minX}) {
            pairs[i]=(sheet,j);used.insert(j)
        }
    }
    return pairs
}

// Let the provider see all panel descriptions together, while keeping the
// printed number and panel sequence under local control.
struct CaptionMetrics {
    let font:CGFloat
    let step:CGFloat
}
private let panelMarker=try! NSRegularExpression(pattern:#"(?:^|(?<=[。；！？\s]))[a-z]，"#)
private let stackedMarker=try! NSRegularExpression(pattern:#"（[A-Z]）"#)
func stackedAnchors(_ text:String) -> [Int] {
    stackedMarker.matches(in:text,range:NSRange(location:0,length:text.utf16.count)).map{$0.range.location}
}
func panelAnchors(_ text:String) -> [Int] {
    panelMarker.matches(in:text,range:NSRange(location:0,length:text.utf16.count)).map{$0.range.location}
}

struct LegendPlan {
    let prefix:String
    let parts:[(String,String)]
    let body:String
    static let letterPanel=try! NSRegularExpression(pattern:#"(?<!\S)\(([A-Z])\)\s*"#)
    static let panel=try! NSRegularExpression(pattern:#"(?<!\S)([a-z])[,，]\s+(?=[\p{L}\d(])"#)
    static let title=try! NSRegularExpression(pattern:#"(?i)^((?:supplementary |extended data )?)(fig(?:ure)?[. ]+|table +)(S?\d+[a-z]?)\s*([|｜.:])\s*"#)
    init?(_ raw:String) {
        let ns=raw as NSString
        guard let m=Self.title.firstMatch(in:raw,range:NSRange(location:0,length:ns.length)) else {return nil}
        let qualifier=ns.substring(with:m.range(at:1)).lowercased()
        let prefixName=qualifier.isEmpty ? "" : (qualifier.hasPrefix("supp") ? "补充" : "扩展数据")
        let isFigure=ns.substring(with:m.range(at:2)).lowercased().hasPrefix("fig")
        let number=ns.substring(with:m.range(at:3))
        prefix=prefixName+(isFigure ? "图 " : "表 ")+number+" | "
        let content=ns.substring(from:NSMaxRange(m.range)),src=content as NSString
        let upper=matches(content,#"(?:^|\s)\(A\)\s*.+?\s\(B\)"#)
        let pieces=(upper ? Self.letterPanel:Self.panel).matches(in:content,range:NSRange(location:0,length:src.length))
        var labels=[(String,String)](),changed=content
        // A sequential series avoids treating an isolated article "a," as a label.
        if isFigure,pieces.count>=2,src.substring(with:pieces[0].range(at:1))==(upper ? "A":"a") {
            var changes=[(NSRange,String)]()
            for hit in pieces {
                let letter=src.substring(with:hit.range(at:1))
                guard Int(letter.utf8.first ?? 0)==(upper ? 65:97)+labels.count else {continue}
                let key=Notation.book.panelKey(letter)
                labels.append((key,letter))
                changes.append((hit.range,key+" "))
            }
            if labels.count>1 {
                let result=NSMutableString(string:content)
                for (range,s) in changes.reversed() {result.replaceCharacters(in:range,with:s)}
                changed=result as String
            } else {labels.removeAll()}
        }
        body=changed
        parts=labels
    }
    func restore(_ text:String) -> String? {
        var value=text
        // A block with an empty panel, a reordered label or a lost label
        // is kept in its original form on both sides of the column boundary.
        var last=text.startIndex
        for (idx,pair) in parts.enumerated() {
            guard let r=text.range(of:pair.0,range:last..<text.endIndex) else {return nil}
            if idx>0 && !matches(String(text[last..<r.lowerBound]),#"[\p{L}\p{N}]"#) {return nil}
            last=r.upperBound
        }
        if !parts.isEmpty && !matches(String(text[last...]),#"[\p{L}\p{N}]"#) {return nil}
        for (key,letter) in parts {
            value=value.replacingOccurrences(of:key,with:letter.first?.isUppercase==true ? "（"+letter+"）" : letter+"，")
        }
        value=value.replacingOccurrences(of:#"(?<=[a-z]，)\s*[,，]?\s*"#,with:"",options:.regularExpression)
        value=value.replacingOccurrences(of:#"(?i)^(?:图|表|fig(?:ure)?\.?|table)\s*S?\d+\s*[|｜:：.]\s*"#,with:"",options:.regularExpression)
        return prefix+value
    }
}

func normalizeTerms(_ s:String,source:String) -> String {
    var value=s
    if matches(source,#"(?i)\bCILs?\b|\binterlayers?\b"#) {
        for term in ["阴极","PDI","PDINN","PDISNN","PDI2SNN"] {
            value=value.replacingOccurrences(of:term+"界面层",with:term+"中间层")
            value=value.replacingOccurrences(of:term+"夹层",with:term+"中间层")
        }
    }
    return value
}

// The source masks never move. Only after all of them are cleared, redistribute
// the translated lines inside a contiguous run of prose in the same column.
func rebalance(_ jobs:inout [(Block,Layout)], _ page:CGSize) -> Int {
    let w=page.width
    let candidates=jobs.indices.filter{i in
        let (b,f)=jobs[i]
        guard !b.heading,!b.label,!f.dark,f.spans.isEmpty,b.lines.count>=2,
              b.r.width>w*0.30,b.r.minY>page.height*0.042,
              !caption(b),!tableTitle(b),!b.lines[0].vertical else {return false}
        return !jobs.contains{other,_ in
            caption(other) && other.r.maxX<b.r.minX && abs(other.r.maxY-b.r.maxY)<6
        }
    }.sorted{jobs[$0].0.r.maxY>jobs[$1].0.r.maxY}
    var groups=[[Int]]()
    for i in candidates {
        let (b,fit)=jobs[i]
        if let slot=groups.indices.last(where:{idx in
            guard let j=groups[idx].last else {return false}
            let (a,prev)=jobs[j], em=prev.font
            let gap=a.r.minY-b.r.maxY
            return abs(a.r.minX-b.r.minX)<2.2 && abs(a.r.maxX-b.r.maxX)<2.8 &&
                gap >= -em*0.59 && gap<em*0.64 && abs(em-fit.font)<em*0.09
        }) {groups[slot].append(i)} else {groups.append([i])}
    }
    var moved=0
    for ids in groups where ids.count>=2 {
        let bounds=ids.reduce(CGRect.null){$0.union(jobs[$1].0.r)}
        let hasObstacle=jobs.indices.contains{j in
            !ids.contains(j) && jobs[j].0.r.intersects(bounds.insetBy(dx:4,dy:4))
        }
        if hasObstacle {continue}
        let free=ids.map{i in jobs[i].0.r.height-jobs[i].1.step*CGFloat(jobs[i].1.rows.count)}
        let em=jobs[ids[0]].1.font,room=bounds.height
        if (free.max() ?? 0)<em*1.25 {continue}
        var fits=ids.map{jobs[$0].1}
        let spacing=em*0.54*CGFloat(ids.count-1)
        func lineSum(_ fs:[Layout]) -> CGFloat {
            fs.reduce(0){$0+CGFloat($1.rows.count)*$1.font}
        }
        if lineSum(fits)*1.50+spacing<room*0.92 {
            let larger=ids.map {i -> Layout in
                let (b,f)=jobs[i]
                let alt=layout(b,f.output,lightInk:false,growth:1.065)
                if let alt=alt,alt.font>=f.font {return alt}
                return f
            }
            if lineSum(larger)*1.42+spacing<=room {fits=larger}
        }
        let ratio=min(1.66,(room-spacing)/lineSum(fits))
        if ratio<1.32 {continue}
        var top=bounds.maxY
        let rest=max(0,room-spacing-lineSum(fits)*ratio)
        let gap=em*0.54+min(em*0.64,rest/CGFloat(ids.count))
        var draft=[(Block,Layout)]()
        for (k,i) in ids.enumerated() {
            var block=jobs[i].0,fit=fits[k]
            fit.step=fit.font*ratio
            let height=fit.step*CGFloat(fit.rows.count)
            block.r.origin.y=top-height
            block.r.size.height=height
            top=block.r.minY-gap
            draft.append((block,fit))
        }
        guard let bottom=draft.last?.0.r.minY,bottom>=bounds.minY-0.05,
              zip(ids,draft).allSatisfy({abs(jobs[$0].0.r.maxY-$1.0.r.maxY)<min(room*0.28,page.height*0.14)}) else {continue}
        for (k,i) in ids.enumerated(){jobs[i]=draft[k]}
        moved+=1
    }
    return moved
}
