import Foundation
import PDFKit

// PDFKit may return the second half of a word followed by a newline in the
// next physical row. Only remove the space when both baselines are adjacent.
func isWrappedWord(_ s:String) -> Bool {
    matches(s,#"^[a-z][^\s]{0,31}\r?\n\S"#)
}
func appendRow(_ left:String,_ row:String) -> String {
    let text=row.replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
    if isWrappedWord(row),let end=left.last,end.isLetter || end.isNumber {return left+text}
    if left.hasSuffix("-") {
        let keep=matches(left,#"(?i)\b(?:field|charge|voltage|short|open|free|non|light|photo|time|high|low|room|state|trade|donor|electron|hole|power|single|double|active|small|large|the|cross|long|well|self|p|n|[A-Z]+-L)-$"#)
        if keep || text.first?.isUppercase==true || text.first?.isNumber==true {return left+text}
        if text.first?.isLowercase==true {return String(left.dropLast())+text}
    }
    return left+" "+text
}

// Consolidate justified words only inside the margins of a nearby prose
// line. A clear column gutter or table interrupts the run.
func baselineRuns(_ lines:[Line],_ width:CGFloat) -> [Line] {
    let anchors=lines.filter{!$0.ocr && !$0.vertical && $0.r.width>width*0.2 && $0.text.count>=28 && matches($0.text,#"[a-z]{3,} +[a-zA-Z]{2,}"#)}
    if anchors.isEmpty {return lines}
    var result=lines,excluded=Set<Int>()
    let rows=lines.indices.filter{!lines[$0].ocr && !lines[$0].vertical && lines[$0].pointSize>=6}
    for i in rows where !excluded.contains(i) && lines[i].r.width<width*0.40 {
        let l=lines[i],em=l.pointSize
        guard matches(l.text,#"[A-Za-z]"#),!l.reservedTail,!headingText(l.text) else {continue}
        guard let guide=anchors.first(where:{r in
            let dy=abs(r.r.midY-l.r.midY)
            return abs(r.r.minX-l.r.minX)<em*1.15 && dy>em*0.85 && dy<em*1.84 &&
                abs(r.pointSize-em)<em*0.08 && r.r.width<width*0.53
        }) else {continue}
        let group=rows.filter{j in
            let b=lines[j]
            return !excluded.contains(j) && !b.reservedTail && abs(b.r.midY-l.r.midY)<em*0.29 &&
                b.r.minX>=l.r.minX-0.4 && b.r.maxX<=guide.r.maxX+em*0.83 && abs(b.pointSize-em)<em*0.1
        }.sorted{lines[$0].r.minX<lines[$1].r.minX}
        guard group.first==i,group.count>=2,let last=group.last,
              lines[last].r.maxX>guide.r.maxX-em*1.5 else {continue}
        let gaps=zip(group,group.dropFirst()).map{lines[$1].r.minX-lines[$0].r.maxX}
        guard gaps.allSatisfy({$0 >= -em*0.12 && $0<em*1.42}),
              group.count>=3 || (gaps[0]<em*0.98 && !matches(l.text,#"[.!?]$"#)) else {continue}
        let entire=group.map{lines[$0].text}.joined(separator:" ")
        if !matches(entire,#"[a-z]{3,}.*[a-z]{3,}"#) || matches(entire,#"(?:\d+\.\d+\s+){2}"#) {continue}
        result[i].text=entire
        for j in group.dropFirst() {
            result[i].r=result[i].r.union(lines[j].r)
            result[i].scriptForms.merge(lines[j].scriptForms){a,_ in a}
            excluded.insert(j)
        }
    }
    return result.indices.compactMap{excluded.contains($0) ? nil:result[$0]}
}

// Infer zones from the PDF's own text boxes and object bounds. Nothing is
// rasterized or sent to a vision service to classify the page.
struct PageZones {
    var figures=[CGRect]()
    var captions=[Block]()
    var used=Set<Int>()
    init(_ rows:[Line],_ size:CGSize) {
        let w=size.width,h=size.height
        for line in rows where !line.ocr && line.text=="\u{fffc}" && line.r.width>w*0.22 &&
            line.r.height>h*0.1 && line.r.width*line.r.height<w*h*0.67 {
            let substantial=rows.filter{line.r.contains($0.r) && $0.text.count>55 && $0.r.width>w*0.24}
            if substantial.count<3 {figures.append(line.r)}
        }
        for l in rows where matches(l.text,#"(?i)^graphical (?:abstract|summary)$"#) && !l.ocr {
            let a=l.r
            let later=rows.filter{!$0.ocr && $0.r.maxY<a.minY && abs($0.r.minX-a.minX)<4 &&
                matches($0.text,#"(?i)^(?:highlights|key points|abstract|summary|introduction|keywords)$"#)}
            let side=rows.filter{$0.r.minX>a.maxX && abs($0.r.midY-a.midY)<a.height*0.48 && $0.pointSize>=l.pointSize*0.88}
            if let y=later.map({$0.r.maxY}).max(),a.minY-y>h*0.09 {
                let right=side.map{$0.r.minX}.min() ?? w-a.minX
                figures.append(CGRect(x:a.minX-2,y:y+1,width:right-a.minX-1,height:a.minY-y-2))
            }
        }
        // A caption set as separate (A), (B), ... rows is one translation
        // unit even if the individual lines differ greatly in length.
        let order=rows.indices.sorted{rows[$0].r.midY>rows[$1].r.midY}
        for i in order where !rows[i].ocr && matches(rows[i].text,captionStart) {
            let title=rows[i],a=title.r,em=title.pointSize
            guard em>4,!matches(title.text,#"(?i)^fig(?:ure)?[. ]+\d+[a-z][.] "#) else {continue}
            var run=[i],panel=0
            for j in order where rows[j].r.midY<a.midY {
                let r=rows[j]
                if r.ocr || r.vertical || abs(r.r.minX-a.minX)>em*0.54 {continue}
                let delta=rows[run.last!].r.midY-r.r.midY
                if delta<em*0.56 {continue}
                if delta>em*1.7 || abs(r.pointSize-em)>em*0.15 {break}
                if matches(r.text,#"^\([A-Z]\)\s*"#) {
                    guard let code=r.text.utf8.dropFirst().first,Int(code)==65+panel else {break}
                    panel+=1
                } else if panel==0 || matches(r.text,captionStart) {break}
                run.append(j)
            }
            guard panel>=2 else {continue}
            var body=title.text
            for j in run.dropFirst(){body=appendRow(body,rows[j].text)}
            let rect=run.reduce(CGRect.null){$0.union(rows[$1].r)}
            guard body.count<4200 else {continue}
            var head=title;head.lead=""
            captions.append(Block(lines:[head]+run.dropFirst().map{rows[$0]},r:rect,text:body,label:false,heading:false))
            used.formUnion(run)
            // A wide caption below several chart panels, or a narrow caption
            // to the right of an object. Never extend across a prose row.
            if a.minX<w*0.25 {
                let top=rows.filter{$0.r.minY>a.maxY && $0.r.width>w*0.24 && $0.text.count>44 &&
                    $0.pointSize>em*1.03 && matches($0.text,#"[a-z]{4,} [a-z]{2,}"#)}.map{$0.r.minY}.min() ?? h*0.89
                if top-a.maxY>h*0.075 {
                    let zone=CGRect(x:a.minX-3,y:a.maxY+1,width:w-2*a.minX+6,height:top-a.maxY-2)
                    let ticks=rows.filter{zone.contains($0.r) && ($0.vertical || matches($0.text,#"^[-+–−.\d ]+$"#))}
                    if ticks.count>=4 {figures.append(zone)}
                }
            }
        }
    }
    func contains(_ r:CGRect)->Bool {
        figures.contains{$0.contains(CGPoint(x:r.midX,y:r.midY)) && $0.intersection(r).width>r.width*0.8}
    }
}

func pageBlocks(_ source:[Line],_ size:CGSize,images:Bool) -> [Block] {
    let rows=baselineRuns(source,size.width)
    let zones=PageZones(rows,size)
    var plain=[Line]()
    let hasAuthorRow=rows.contains{$0.text.contains("[[C") && $0.r.midY>size.height*0.67 && ($0.text.contains("*,") || referenceIDs($0.text).count>=3)}
    let hasTerms=rows.contains{matches($0.text,#"(?i)rights (?:are )?reserved|© .*elsevier"#)}
    for i in rows.indices where !zones.used.contains(i) {
        var l=rows[i]
        if zones.contains(l.r) {
            if !images {continue}
            l.inFigure=true
        }
        if l.text=="\u{fffc}" || l.text.contains("https://") || matches(l.text,#"(?i)^please cite this article in press"#) {continue}
        if hasTerms && l.r.maxY<size.height*0.115 && matches(l.text,#"(?i)rights (?:are )?reserved|© .*elsevier|data mining, AI training|et al[.],? \d{4},"#) {continue}
        if hasAuthorRow && l.r.midY>size.height*0.68 && l.text.hasPrefix("*") && l.text.contains("[[C") {continue}
        plain.append(l)
    }
    var output=mergeHeadingTails(blocks(plain,width:size.width,images:images))
    for legend in zones.captions {
        let index=output.firstIndex{$0.r.maxY<legend.r.maxY && $0.r.maxX>legend.r.minX} ?? output.endIndex
        output.insert(legend,at:index)
    }
    return output
}
