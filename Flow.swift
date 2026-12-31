import AppKit
import PDFKit
func inlineHeading(_ text:String) -> String? {
    let r=(text as NSString).range(of:#"^[A-Z][A-Za-z0-9α-ω()/– -]{2,59}[.:](?=\s*(?:[A-Z0-9¹²³]|$))"#,options:.regularExpression)
    guard r.location==0 else {return nil}
    let lead=(text as NSString).substring(with:r)
    if lead.split(separator:" ").count>7 || matches(lead,#"(?i)^(?:Fig|Eq|Table|Published|Received|Accepted|https?|doi|No)\b|\b(is|was|are|were|has|have|using)\b"#) {return nil}
    return lead
}
func conventionalHeading(_ title:String) -> Bool {
    matches(title,#"(?i)^(?:(?:materials?|device|film|surface|optical|structural|electrical|electrochemical|photovoltaic|morphological|sample|spectroscopic|physical|chemical|molecular dynamics|DFT|SFG|NMR|UPS|XPS|GIWAXS|AFM|TEM|SEM|UV[–-]vis|statistical)\s+){1,3}(?:characteri[sz]ations?|fabrication|preparation|simulations?|calculations?|measurements?|analysis|methods?|spectroscopy|experiments?|testing|properties)[.:]$|^(?:synthesis|preparation|fabrication) of [\w–-]{2,21}(?: [\w–-]{2,22}){0,2}[.:]$"#)
}
func publicationLine(_ text:String) -> Bool {
    matches(text,#"(?i)^publish(?:ed)?\s*on\s*line\b"#)
}

func localizedPublication(_ text:String) -> String? {
    if !publicationLine(text) {return nil}
    let rest=text.replacingOccurrences(of:#"(?i)^publish(?:ed)?\s*on\s*line\s*[:：]?\s*"#,with:"",options:.regularExpression)
    if rest.isEmpty {return "在线发表："}
    let ns=rest as NSString
    let months=["jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"]
    for (i,pattern) in [#"^(\d{1,2})\s+([a-zA-Z]{3,9})[.]?,?\s+(\d{4})\.?$"#,
                        #"^([a-zA-Z]{3,9})[.]?\s+(\d{1,2}),?\s+(\d{4})\.?$"#].enumerated() {
        if let re=try? NSRegularExpression(pattern:pattern),
           let m=re.firstMatch(in:rest,range:NSRange(location:0,length:ns.length)),
           let day=Int(ns.substring(with:m.range(at:i+1))), day>=1,day<=31,
           let month=months.firstIndex(of:String(ns.substring(with:m.range(at:2-i)).prefix(3)).lowercased()) {
            return "在线发表："+ns.substring(with:m.range(at:3))+"年\(month+1)月\(day)日"
        }
    }
    return "在线发表："+rest
}

struct Translation {
    var value:String
    var bold=0
    var keep=false
    var column:CaptionMetrics?
}
final class Sheet {
    let src:CGPDFPage
    let size:CGSize
    let items:[Block]
    let references:Int
    var canvas:CGContext?
    var outputs=[Int:Translation]()
    init(_ src:CGPDFPage,_ size:CGSize,_ items:[Block],_ references:Int,_ canvas:CGContext?) {
        self.src=src;self.size=size;self.items=items;self.references=references;self.canvas=canvas
    }
    func candidate(_ i:Int) -> Bool {
        let b=items[i]
        if b.r.minX>size.width*0.46 && items.contains(where:{ other in
            other.r.maxX < b.r.minX && abs(other.r.maxY-b.r.maxY)<4 &&
                matches(other.text,#"(?i)^(?:fig(?:ure)?[. ]+|table )\d+\s*[|.:]"#)
        }) {return false}
        if b.r.minY<size.height*0.17 && b.r.width>size.width*0.57 &&
            matches(b.text,#"(?i)\b(?:laboratory of|university of|institute of|department of|correspondence to)\b"#) {return false}
        if matches(b.text,#"(?i)^\d*\s*(?:department|faculty|school|institute|university|centre|center|laboratory) (?:of|for) "#) {return false}
        return !b.heading && !b.label && b.r.width>size.width*0.16 &&
            b.r.midY>size.height*0.045 && b.r.midY<size.height*0.952 &&
            !b.text.contains(" | ") && !matches(b.text,#"(?i)^(?:fig(?:ure)?[. ]+\d+\s*[|.:]|table +\d|article$|published|received|accepted|copyright|©|nature [a-z]+\s*\|)"#)
    }
}
func isContinuation(_ a:Block,_ b:Block) -> Bool {
    let part=a.text.replacingOccurrences(of:#"\[\[C\d+\]\]"#,with:"",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
    let next=b.text
    guard let end=a.lines.last,let start=b.lines.first,start.lead.isEmpty,
          part.count>=8, next.count>=6, part.count+next.count<=3550,
          end.r.width>=a.r.width*0.69 || part.hasSuffix("-"),
          !matches(part,#"[.!?:;。！？][”’"')\]\d,–-]*$"#),
          !matches(next,#"^where\b"#) || matches(part,#"[,;]$"#),
          !matches(part,#"(?i)\b(?:yields|described by|given by|as follows|is defined as|is expressed as)\s*\d*$"#),
          !matches(next,#"^(?:methods|references|conclusions?|acknowledgements?)$"#) else {return false}
    if start.pointSize>0 && end.pointSize>0 && abs(start.pointSize-end.pointSize)>end.pointSize*0.18 {return false}
    if next.first?.isLowercase==true || matches(next,#"^\((?:Fig(?:s)?\.|Table|Supplementary (?:Fig\.|Table)|Extended Data Fig\.)[^)]{1,42}\)\s+[a-z]"#) {return true}
    return matches(part,#"(?i)(?:\b(?:a|an|the|of|for|more|with|and|or|to|from|by|between|our|in)|,|-)$"#)
}
func combined(_ left:String,_ right:String) -> String {
    if isWrappedWord(right) {return appendRow(left,right)}
    if left.hasSuffix("-") && right.first?.isLowercase==true {
        let keep=matches(left,#"(?i)\b(?:non|field|low|high|light|charge|energy|electron|open|short|long|cross|well|self|n|p)-$"#)
        return (keep ? left : String(left.dropLast()))+right
    }
    return left+" "+right
}
func boundaryLinks(_ here:Sheet,_ next:Sheet?) -> [Int:(Sheet,Int)] {
    var links=figurePairs(here)
    let reserved=Set(links.keys).union(links.values.map{$0.1})
    let prose=here.items.indices.filter{!reserved.contains($0) && here.candidate($0)}
    let w=here.size.width,h=here.size.height
    let left=prose.filter{here.items[$0].r.maxX<w*0.55}
    let right=prose.filter{here.items[$0].r.minX>w*0.46 && here.items[$0].r.width>w*0.22}
    var taken=Set(here.outputs.keys)
    func pair(_ i:Int,_ sheet:Sheet,_ j:Int) {
        if taken.contains(i) || sheet.outputs[j] != nil || (sheet === here && (taken.contains(j) || i>=j)) {return}
        guard isContinuation(here.items[i],sheet.items[j]) else {return}
        links[i]=(sheet,j)
        taken.insert(i)
        if sheet === here {taken.insert(j)}
    }
    if let l=left.last,let r=right.first,here.items[l].r.minY<h*0.28,(here.items[r].r.maxY>h*0.52 || abs((left.first.map{here.items[$0].r.maxY} ?? 0)-here.items[r].r.maxY)<max(12,h*0.04)) {
        pair(l,here,r)
    }
    guard let after=next,let i=prose.last,here.items[i].r.minY<h*0.24 else {return links}
    let a=here.items[i]
    let floats=after.items.indices.filter{tableTitle(after.items[$0]) || caption(after.items[$0])}
    let tails=Set(figurePairs(after).values.map{$0.1})
    guard let j=after.items.indices.first(where:{j in
        guard !tails.contains(j),after.candidate(j) else {return false}
        let block=after.items[j]
        if floats.contains(where:{$0<j && after.items[$0].r.minY>block.r.maxY}) {
            let em=a.lines.last!.pointSize
            return block.r.width>a.r.width*0.68 && block.r.width<a.r.width*1.35 &&
                abs(block.lines.first!.pointSize-em)<em*0.1
        }
        return true
    }),after.items[j].r.maxY>after.size.height*0.45 || floats.contains(where:{$0<j}) else {return links}
    let b=after.items[j]
    // Do not bridge across a new section on the next page.
    if after.items.prefix(j).contains(where:{$0.heading && $0.r.midY<after.size.height*0.94 && $0.r.intersects(CGRect(x:b.r.minX,y:b.r.maxY,width:b.r.width,height:after.size.height))}) {return links}
    if here.items.dropFirst(i+1).contains(where:{$0.heading && $0.r.midY>h*0.05 && $0.r.minY<a.r.minY}) {return links}
    pair(i,after,j)
    return links
}

// Score cuts near the space available in each box. Never cut through a formula,
// Latin word or numeral. Prefer a complete Chinese sentence, then a clause.
func splitTranslated(_ s:String,_ a:Block,_ b:Block,_ bold:Int) -> (String,String,CaptionMetrics?)? {
    let isLegend=caption(a)
    let chars=Array(s)
    if chars.count<2 {return nil}
    func capacity(_ block:Block) -> Double {
        let em=max(4,block.lines.first?.pointSize ?? 8)
        return Double(block.r.width*block.r.height/(em*em))
    }
    let amount=capacity(a)/(capacity(a)+capacity(b))
    let target=0.55*amount+0.45*Double(a.text.count)/Double(a.text.count+b.text.count)
    let stop="。！？；", comma="，、：,; "
    var options=[(Double,Int)](),inToken=false,offset=0
    for k in 1..<chars.count {
        let l=chars[k-1],r=chars[k]
        offset+=l.utf16.count
        if l=="[" && r=="[" {inToken=true}
        if k>=2 && l=="]" && chars[k-2]=="]" {inToken=false}
        if r=="[" && k+2<chars.count && chars[k+1]=="[" && chars[k+2]=="C" {continue}
        if inToken || offset<bold || "（《‘“(".contains(l) || "，；：。！？、）》”’),.".contains(r) {continue}
        if l.isASCII && r.isASCII && !l.isWhitespace && !r.isWhitespace {continue}
        let ratio=Double(k)/Double(chars.count)
        let deviation=abs(ratio-target)
        let panel=isLegend && k+1<chars.count && r.isASCII && r.isLowercase && chars[k+1]=="，" && (l.isWhitespace || stop.contains(l))
        if isLegend && k>1 && l=="，" && chars[k-2].isASCII && chars[k-2].isLowercase {continue}
        let penalty=panel ? -0.25 : (stop.contains(l) ? 0.0 : (comma.contains(l) ? 0.14 : 0.23))
        let overflow=max(ratio/max(0.04,amount),(1-ratio)/max(0.04,1-amount))
        options.append((deviation+penalty+max(0,overflow-1.32)*0.23,k))
    }
    for (_,i) in options.sorted(by:{$0.0<$1.0}).prefix(12) {
        let first=String(chars[..<i]).trimmingCharacters(in:.whitespacesAndNewlines)
        let last=String(chars[i...]).trimmingCharacters(in:.whitespacesAndNewlines)
        var block=a;block.boldPrefix=bold
        guard !first.isEmpty,!last.isEmpty,!last.hasPrefix("[[C"),
              var l=layout(block,first,lightInk:false),var r=layout(b,last,lightInk:false,legend:isLegend) else {continue}
        if !isLegend {return (first,last,nil)}
        // Use one type size across both columns. Remeasure the shorter side
        // before choosing the leading, since its line count can change.
        let size=min(l.font,r.font)
        if size<(a.lines.first?.pointSize ?? 7)*0.81 {continue}
        let target=CaptionMetrics(font:size,step:size*1.56)
        if l.font>size {
            guard let adjusted=layout(block,first,lightInk:false,column:target),adjusted.font==size else {continue}
            l=adjusted
        }
        if r.font>size {
            guard let adjusted=layout(b,last,lightInk:false,column:target),adjusted.font==size else {continue}
            r=adjusted
        }
        return (first,last,CaptionMetrics(font:size,step:min(l.step,r.step)))
    }
    return nil
}
func markers(_ text:String) -> [String] {
    let ns=text as NSString
    return marker.matches(in:text,range:NSRange(location:0,length:ns.length)).map{ns.substring(with:$0.range)}.sorted()
}
struct Plan {
    let index:Int
    let title:Int?
    let body:Int
    let follow:(Sheet,Int)?
    let legend:LegendPlan?
}
func translatePage(_ here:Sheet,_ next:Sheet?,_ index:Int,_ total:Int) throws -> (Int,Int) {
    let links=boundaryLinks(here,next)
    let held=Set(links.values.compactMap{$0.0 === here ? $0.1:nil})
    var texts=[String](),plans=[Plan]()
    for (i,b) in here.items.enumerated() where here.outputs[i]==nil && !held.contains(i) {
        if let value=localizedPublication(b.text) {
            here.outputs[i]=Translation(value:value);continue
        }
        let lead=b.lines.first?.lead ?? ""
        var raw=b.text, lines=b.lines, title:Int?
        if !caption(b) && !tableTitle(b) && !lead.isEmpty && raw.hasPrefix(lead) && raw.count>lead.count {
            title=texts.count
            texts.append(lead)
            raw=String(raw.dropFirst(lead.count)).trimmingCharacters(in:.whitespaces)
        }
        if let (other,j)=links[i] {
            raw=combined(raw,other.items[j].text)
            lines+=other.items[j].lines
        }
        let bullet=matches(raw,#"^[•●▪]\s*\S"#)
        if bullet {raw=String(raw.dropFirst()).trimmingCharacters(in:.whitespaces)}
        raw=raw.replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
        let legend=LegendPlan(raw).flatMap{$0.body.isEmpty ? nil:$0}
        plans.append(Plan(index:i,title:title,body:texts.count,follow:links[i],legend:legend))
        texts.append(Notation.book.protect(legend?.body ?? raw,lines,legend:legend != nil))
    }
    var glossary=[String:String]()
    for tag in Set(texts.flatMap(markers)) {glossary[tag]=Notation.book.legend(tag)}
    try send(["symbols":glossary,"page":index+1,"total":total,"texts":texts,"labels":here.items.filter{$0.label}.count,"references":here.references,"joined":links.count])
    guard let reply=readLine(),let values=try? JSONDecoder().decode([String].self,from:Data(reply.utf8)),values.count==texts.count else {
        throw Failure("译文数量不一致或任务已取消")
    }
    var kept=0,joined=0
    for p in plans {
        let b=here.items[p.index]
        var value=values[p.body].trimmingCharacters(in:.whitespacesAndNewlines)
        let original=texts[p.body]
        let expected=referenceIDs(original)
        if !expected.isEmpty {
            value=value.replacingOccurrences(of:#"\s+(?=\[\[C\d+\]\])"#,with:"",options:.regularExpression)
        }
        var invalid=markers(value) != markers(original) || !anchoredReferences(original,value) || value.isEmpty ||
                    (p.title.map{values[$0].isEmpty || markers(values[$0]) != markers(texts[$0])} ?? false)
        let unchanged=value==original && p.title==nil
        if let legend=p.legend {
            if let restored=legend.restore(value) {value=restored} else {invalid=true}
        }
        if matches(b.text,#"^[•●▪]\s*\S"#),let dot=b.text.first {
            value=String(dot)+" "+value.replacingOccurrences(of:#"^[•●▪-]\s*"#,with:"",options:.regularExpression)
        }
        value=normalizeTerms(value,source:original)
        var bold=0
        if let j=p.title {
            let header=values[j].trimmingCharacters(in:CharacterSet(charactersIn:"*# ：:。.\n"))
            if !header.isEmpty {
                let prefix=header+(texts[j].hasSuffix(":") ? "：" : "。")
                bold=prefix.utf16.count
                value=prefix+value
            }
        }
        var result=Translation(value:value,bold:bold,keep:invalid || unchanged)
        if let (sheet,j)=p.follow {
            if !result.keep,let (x,y,column)=splitTranslated(value,b,sheet.items[j],bold) {
                result.value=x
                result.column=column
                sheet.outputs[j]=Translation(value:y,column:column)
                joined+=1
            } else {
                result.keep=true
                sheet.outputs[j]=Translation(value:"",keep:true)
                if !invalid {kept+=1}
            }
        }
        if invalid {kept+=1}
        here.outputs[p.index]=result
    }
    return (kept,joined)
}
