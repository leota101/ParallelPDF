import AppKit
import CoreText
import PDFKit

// Keep a formula atomic during translation, line breaking and page splitting.
// Superscripts and subscripts share one horizontal origin next to the base.
struct Atom: Hashable {
    var base:String
    var upper=""
    var lower=""
    var before=""
}
struct Formula: Hashable {
    var atoms:[Atom]
    init(_ base:String, up:String="", down:String="", before:String="") {
        atoms=[Atom(base:base,upper:up,lower:down,before:before)]
    }
    init(_ parts:[Atom]) { atoms=parts }
    var readable:String {
        atoms.map { a in
            var result=a.before.isEmpty ? "" : "^{"+a.before+"}"
            result+=a.base
            if !a.lower.isEmpty {result+="_{"+a.lower+"}"}
            if !a.upper.isEmpty {result+="^{"+a.upper+"}"}
            return result
        }.joined()
    }
}
let marker=try! NSRegularExpression(pattern:#"\[\[[MC]([0-9]+)\]\]"#)
final class Notation {
    static let book=Notation()
    var formulas=[String:Formula]()
    var citations=[String:String]()
    var fragments=[String:(CGImage,CGFloat,CGFloat)]()
    var serial=0
    var panels=[String:String]()
    func panelKey(_ letter:String) -> String {
        serial+=1
        let key="[[M\(serial)]]"
        panels[key]="figure panel "+letter
        return key
    }
    func cite(_ digits:String) -> String {
        let id="[[C\(citations.count+1)]]"
        citations[id]=digits
        return id
    }
    func fragment(_ image:CGImage, width:CGFloat, height:CGFloat) -> String {
        serial+=1
        let id="[[M\(serial)]]"
        fragments[id]=(image,width,height)
        return id
    }
    func legend(_ tag:String) -> String? {
        if let panel=panels[tag] {return panel}
        if let n=citations[tag] {return "reference "+n}
        if fragments[tag] != nil {return "original inline scientific notation"}
        return formulas[tag]?.readable
    }
    var keys=[Formula:String]()
    func key(_ value:Formula) -> String {
        if let token=keys[value] {return token}
        serial+=1
        let token="[[M\(serial)]]"
        formulas[token]=value
        keys[value]=token
        return token
    }
    // Small runs are measured from the PDF. Do not infer subscripts merely from capitals.
    func measured(_ t:String, source:NSAttributedString, actual:NSRange, em:CGFloat, page:PDFPage) -> [String:Formula] {
        let raw=t as NSString
        var small=[NSRange]()
        source.enumerateAttribute(.font,in:actual) { value,r,_ in
            guard let f=value as? NSFont, f.pointSize < em*0.85, f.pointSize > em*0.35 else {return}
            small.append(NSRange(location:r.location-actual.location,length:r.length))
        }
        if small.isEmpty {return [:]}
        var map=[String:Formula]()
        for token in Self.words.matches(in:t,range:NSRange(location:0,length:raw.length)) {
            let tokenStr=raw.substring(with:token.range)
            let ranges=small.map{NSIntersectionRange($0,token.range)}.filter{$0.length>0}
            if ranges.isEmpty || tokenStr.count>32 || !matches(tokenStr,#"[A-Za-zα-ω]"#) {continue}
            var parts=[Atom](), pos=token.range.location,valid=true
            for sub in ranges {
                if sub.location>pos {
                    let base=raw.substring(with:NSRange(location:pos,length:sub.location-pos))
                    parts.append(Atom(base:base))
                }
                let string=raw.substring(with:sub)
                guard !parts.isEmpty, string.count<=7 else {valid=false;break}
                let subIndex=actual.location+sub.location
                let upper:Bool
                if let run=page.selection(for:NSRange(location:subIndex,length:sub.length)),run.string==string,
                   let main=page.selection(for:NSRange(location:subIndex-1,length:1)),
                   let offset=raised(page,run.bounds(for:page),main.bounds(for:page),em:em) {
                    upper=offset
                } else {
                    upper=matches(string,#"^[+−-]"#) || matches(parts.last!.base,#"[a-z]{3,}$"#)
                }
                if upper {parts[parts.count-1].upper=string}
                else {parts[parts.count-1].lower=string}
                pos=NSMaxRange(sub)
            }
            if !valid || parts.isEmpty {continue}
            if pos<NSMaxRange(token.range) {parts.append(Atom(base:raw.substring(with:NSRange(location:pos,length:NSMaxRange(token.range)-pos))))}
            // References are already protected by occurrence before formula matching.
            if matches(tokenStr,#"^[a-z]{2,}\d+$|^[A-Za-z][a-z]{3,}\d+$"#) {continue}
            if parts.count==1 && matches(parts[0].upper,#"^\d+$"#) {
                let end=NSMaxRange(token.range)
                let rest=raw.substring(from:end)
                let extensionRange=(rest as NSString).range(of:#"^(?:[,–-]\d{1,3})+"#,options:.regularExpression)
                if extensionRange.location==0 {
                    let suffix=(rest as NSString).substring(with:extensionRange)
                    parts[0].upper+=suffix
                    map[tokenStr+suffix]=Formula(parts)
                    continue
                }
            }
            map[tokenStr]=Formula(parts)
        }
        return map
    }
    // PDFKit text offsets can drift at ligatures and line breaks. Query the ink
    // spatially within the actual selection, rather than using UTF-16 offsets as glyph indices.
    func raised(_ page:PDFPage,_ run:CGRect,_ main:CGRect,em:CGFloat) -> Bool? {
        func center(_ box:CGRect) -> CGFloat? {
            var hits=[CGFloat]()
            for frac in [0.26,0.5,0.74] {
                let i=page.characterIndex(at:CGPoint(x:box.minX+box.width*0.45,y:box.minY+box.height*frac))
                guard i>=0,i<page.numberOfCharacters else {continue}
                let ink=page.characterBounds(at:i)
                if ink.height>0 && ink.midX>=box.minX-1 && ink.midX<box.maxX+1 && ink.midY>=box.minY && ink.midY<=box.maxY {hits.append(ink.midY)}
            }
            return hits.sorted().dropFirst(hits.count/2).first
        }
        guard let y=center(run),let base=center(main),abs(y-base)>em*0.12 else {return nil}
        return y>base
    }
    static let words=try! NSRegularExpression(pattern:#"[a-zA-Z0-9α-ωΑ-Ω]+"#)
    static let units=try! NSRegularExpression(pattern:#"(?<![A-Za-z])((?:\d[\d,.]*\s*(?:(?:[mμµ]?[lL]|°C|[mμµn]?g)\s+)?)?(?:[kcmnμµu]?m(?:ol)?|[mμµn]?l|[mμµn]?L|min|[mkμµnp]?s|Hz|K|h|V|A|W|[mkμµ]?g|eV|Pa))\s*(?:\^\{?([−+\-]?\d+)\}?|([−–\-]\s*[1-9]\d?)|([⁻⁺]?[⁰¹²³⁴⁵⁶⁷⁸⁹]+))(?![a-zA-Z0-9])"#)
    static let greek=try! NSRegularExpression(pattern:#"([α-ωΑ-Ω])(?:([a-z])\s?([A-Z])|([A-Z])\s?([a-z])|([a-z])|(\(\d+\)))(?![A-Za-z])"#)
    static let isotope=try! NSRegularExpression(pattern:#"(?<![a-zA-Z0-9])(\d{1,3})\s?(H|C|N|P|F|Si|B|S)(?=\s*(?:NMR|spectr|resonance))"#)
    static let latex=try! NSRegularExpression(pattern:#"(?<![A-Za-z0-9])(?:\\\(|\$)?(\\(?:gamma|alpha|beta|eta|sigma|theta|chi|mu|Delta|epsilon|omega)|[α-ωΑ-ΩA-Za-z])((?:[_^](?:\{[A-Za-z0-9+−-]{1,8}\}|[A-Za-z0-9])){1,2})(?:\\\)|\$)?(?![a-zA-Z0-9])"#)
    static let script=try! NSRegularExpression(pattern:#"([_^])\{?([A-Za-z0-9+−-]+)\}?"#)
    // One Core Text run per measured quantity. Handle ranges and uncertainty
    // before a simple unit suffix can consume the last number in the range.
    static let protocolID=try! NSRegularExpression(pattern:#"(?<![A-Za-z0-9])ISOS-[A-Za-z]{1,3}-[1-9](?:[A-Za-z])?\b"#)
    static let measures=try! NSRegularExpression(pattern:#"(?<![A-Za-z0-9_.])(?:[±+−-]\s*)?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?(?:\s*(?:±|[–−-])\s*(?:[−-]\s*)?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?)?\s*(?:°(?:\s?[CF])?(?:\s*[–−-]\s*\d+(?:\.\d+)?\s*°)?|%|(?:[mkμµn]?eV|[mμµk]?V|[kMG]?Hz|[μµnmk]?m|[μµn]g|(?<=\s)g|[μµn]?l|[km]?Pa|rpm|kDa|Ω|K)\b)(?![A-Za-z0-9⁰¹²³⁴⁵⁶⁷⁸⁹]|\s*[−-]\d)"#)
    static let scientific=try! NSRegularExpression(pattern:#"(?<![\d.])(\d+(?:\.\d+)?)\s*[×(]\s*10([%−-]\d{1,2})\s+([a-zA-Z]{1,3}\s+cm)([−-]\d{1,2})\b"#)
    static let powerRange=try! NSRegularExpression(pattern:#"(?<![A-Za-z0-9])((?:\d[\d,]*(?:\.\d+)?\s*[–−-]\s*\d[\d,]*(?:\.\d+)?\s*|\d+(?:\.\d+)?\s*(?:[μµmk]?W|[μµmk]?A|S)\s+)(?:[μµkcmn]?m|mol|s))\s*([−–-]\d{1,2})(?![A-Za-z0-9])"#)
    static let materials=try! NSRegularExpression(pattern:#"(?<![A-Za-z0-9])(?:[A-Z][A-Za-z0-9-]{0,16}\d[A-Za-z0-9-]{0,10}:\s*[A-Z][A-Za-z0-9-]{1,18}|[A-Z]{2,6}\d{1,3}[A-Za-z0-9-]{0,9}|[A-Z]{2,6}-[A-Za-z]{1,5}\d{1,3})(?![A-Za-z0-9])"#)
    func protect(_ input:String,_ lines:[Line],legend:Bool=false) -> String {
        var output=input
        func replace(_ pattern:NSRegularExpression, _ parse:([String])->Formula?) {
            let ns=output as NSString
            let ms=pattern.matches(in:output,range:NSRange(location:0,length:ns.length))
            let dst=NSMutableString(string:output)
            for m in ms.reversed() {
                let parts=(0..<m.numberOfRanges).map{m.range(at:$0).location==NSNotFound ? "" : ns.substring(with:m.range(at:$0))}
                if let formula=parse(parts) {dst.replaceCharacters(in:m.range,with:key(formula))}
            }
            output=dst as String
        }
        replace(Self.protocolID) {p in Formula(p[0])}
        replace(Self.latex) {p in
            let names=["gamma":"γ","alpha":"α","beta":"β","eta":"η","sigma":"σ","theta":"θ","chi":"χ","mu":"μ","Delta":"Δ","epsilon":"ε","omega":"ω"]
            let base=names[String(p[1].dropFirst())] ?? p[1]
            var up="",down=""
            let ns=p[2] as NSString
            for hit in Self.script.matches(in:p[2],range:NSRange(location:0,length:ns.length)) {
                if ns.substring(with:hit.range(at:1))=="^" {up=ns.substring(with:hit.range(at:2))}
                else {down=ns.substring(with:hit.range(at:2))}
            }
            return Formula(base,up:up,down:down)
        }
        if legend {
            output=output.replacingOccurrences(of:#"(?<=\w)-based\b"#,with:" based",options:.regularExpression)
            replace(Self.materials) {p in
                if matches(p[0],#"^[MC]\d+$"#) {return nil}
                if p[0].hasSuffix("-based") {return nil}
                return Formula(p[0])
            }
        }
        replace(Self.scientific) {p in
            let exp="−"+String(p[2].dropFirst())
            return Formula([Atom(base:p[1]+" × 10",upper:exp),Atom(base:" "+p[3],upper:p[4])])
        }
        replace(Self.powerRange) {p in Formula(p[1],up:p[2].replacingOccurrences(of:"-",with:"−"))}
        replace(Self.units) {p in
            var exp=(p[2]+p[3]+p[4]).replacingOccurrences(of:" ",with:"").precomposedStringWithCompatibilityMapping
            for hyphen in ["-","–"] {exp=exp.replacingOccurrences(of:hyphen,with:"−")}
            return Formula(p[1],up:exp)
        }
        output=output.replacingOccurrences(of:#"(?<![\dA-Za-z])%(?=\d+\.\d+\s*(?:meV|eV)\b)"#,with:"−",options:.regularExpression)
        replace(Self.measures) {p in
            // Avoid consuming the numerical part of an already protected tag.
            Formula(p[0].replacingOccurrences(of:#"\s+°(?![CF])"#,with:"°",options:.regularExpression))
        }
        replace(Self.isotope) {p in Formula(p[2],before:p[1])}
        replace(Self.greek) {p in
            if !p[7].isEmpty {return Formula(p[1],up:p[7])}
            if !p[6].isEmpty && !["γ","σ","θ","η","ε","χ"].contains(p[1]) {return nil}
            return Formula(p[1],up:p[3]+p[4],down:p[2]+p[5]+p[6])
        }
        var found=[String:Formula]()
        for l in lines {found.merge(l.scriptForms){a,_ in a}}
        for (name,f) in found where name.contains(",") || name.contains("–") || name.contains("-") {
            let escaped=NSRegularExpression.escapedPattern(for:name)
            output=output.replacingOccurrences(of:"(?<![a-zA-Z0-9])"+escaped+"(?![a-zA-Z0-9])",with:key(f),options:.regularExpression)
        }
        if !found.isEmpty { replace(Self.words){ p in matches(p[0],#"^[MC][0-9]+$"#) ? nil : found[p[0]] } }
        return output
    }
}
private final class FormulaRun {
    let glyphs:[(CTLine,CGFloat,CGFloat)]
    let width:CGFloat
    let em:CGFloat
    var image:CGImage?
    var imageHeight:CGFloat=0
    init(_ fragment:(CGImage,CGFloat,CGFloat),_ size:CGFloat) {
        image=fragment.0
        em=size
        glyphs=[]
        width=size*fragment.1
        imageHeight=size*fragment.2
    }
    init(_ formula:Formula,_ size:CGFloat,_ color:NSColor) {
        var elements=[(CTLine,CGFloat,CGFloat)](),x:CGFloat=0
        func place(_ str:String,_ y:CGFloat) -> CGFloat {
            if str.isEmpty {return 0}
            let pt=y==0 ? size : size*0.68
            let font=CTFontCreateWithName("TimesNewRomanPSMT" as CFString,pt,nil)
            let line=CTLineCreateWithAttributedString(NSAttributedString(string:str,attributes:[.font:font,.foregroundColor:color]))
            elements.append((line,x,y*size))
            return CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))
        }
        for a in formula.atoms {
            x+=place(a.before,0.39)
            x+=place(a.base,0)
            let top=place(a.upper,0.39),bottom=place(a.lower,-0.19)
            x+=max(top,bottom)
        }
        glyphs=elements
        width=x+size*0.06
        em=size
    }
    func placeholder() -> NSAttributedString {
        var cb=CTRunDelegateCallbacks(version:kCTRunDelegateVersion1,
            dealloc:{Unmanaged<FormulaRun>.fromOpaque($0).release()},
            getAscent:{Unmanaged<FormulaRun>.fromOpaque($0).takeUnretainedValue().em*0.89},
            getDescent:{Unmanaged<FormulaRun>.fromOpaque($0).takeUnretainedValue().em*0.23},
            getWidth:{Unmanaged<FormulaRun>.fromOpaque($0).takeUnretainedValue().width})
        let delegate=CTRunDelegateCreate(&cb,Unmanaged.passRetained(self).toOpaque())!
        return NSAttributedString(string:"\u{fffc}",attributes:[NSAttributedString.Key(kCTRunDelegateAttributeName as String):delegate,.foregroundColor:NSColor.clear])
    }
}
let citationAttribute=NSAttributedString.Key("ParallelPDF.Citation")
func substituteFormulas(_ attributes:NSMutableAttributedString,_ size:CGFloat,_ color:NSColor) {
    let s=attributes.string,ns=s as NSString
    for m in marker.matches(in:s,range:NSRange(location:0,length:ns.length)).reversed() {
        let tag=ns.substring(with:m.range)
        if let number=Notation.book.citations[tag] {
            let ink=color.whiteComponent>0.5 ? color : NSColor(srgbRed:0.04,green:0.33,blue:0.58,alpha:1)
            let run=FormulaRun(Formula("",up:number),size,ink)
            attributes.replaceCharacters(in:m.range,with:run.placeholder())
            attributes.addAttribute(citationAttribute,value:true,range:NSRange(location:m.range.location,length:1))
        } else if let fragment=Notation.book.fragments[tag] {
            attributes.replaceCharacters(in:m.range,with:FormulaRun(fragment,size).placeholder())
        } else if let f=Notation.book.formulas[tag] {
            attributes.replaceCharacters(in:m.range,with:FormulaRun(f,size,color).placeholder())
        }
    }
}
func paintFormulas(_ row:CTLine,_ c:CGContext,_ origin:CGPoint) {
    for run in CTLineGetGlyphRuns(row) as! [CTRun] {
        let d=CTRunGetAttributes(run) as NSDictionary
        guard let delegate=d[kCTRunDelegateAttributeName] else {continue}
        let ptr=CTRunDelegateGetRefCon(delegate as! CTRunDelegate)
        let f=Unmanaged<FormulaRun>.fromOpaque(ptr).takeUnretainedValue()
        let left=origin.x+CTLineGetOffsetForStringIndex(row,CTRunGetStringRange(run).location,nil)
        if let image=f.image {
            c.draw(image,in:CGRect(x:left,y:origin.y+f.em*0.34-f.imageHeight*0.5,width:f.width,height:f.imageHeight))
        }
        for (part,x,y) in f.glyphs {
            c.textPosition=CGPoint(x:left+x,y:origin.y+y)
            CTLineDraw(part,c)
        }
    }
}
