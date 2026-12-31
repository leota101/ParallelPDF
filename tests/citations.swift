import AppKit
import CoreText
import PDFKit
var box=CGRect(x:0,y:0,width:365,height:340)
let doc=CGContext(URL(fileURLWithPath:CommandLine.arguments[1]) as CFURL,mediaBox:&box,nil)!
func row(_ y:CGFloat,_ s:String,_ scripts:[String]=[],_ pt:CGFloat=10) {
    let a=NSMutableAttributedString(string:s,attributes:[.font:NSFont(name:"TimesNewRomanPSMT",size:pt)!])
    var start=0
    for marker in scripts {
        let r=(s as NSString).range(of:marker,options:.literal,range:NSRange(location:start,length:a.length-start))
        precondition(r.location != NSNotFound)
        a.addAttributes([.font:NSFont(name:"TimesNewRomanPSMT",size:pt*0.65)!, .baselineOffset:pt*0.4],range:r)
        start=NSMaxRange(r)
    }
    doc.textPosition=CGPoint(x:18,y:y)
    CTLineDraw(CTLineCreateWithAttributedString(a),doc)
}
doc.beginPDFPage(nil)
row(310,"Work on these devices1–3 has grown over the past decade4,5.",["1–3","4,5"])
row(294,"The new method improves chemical stability.7 The effect is lasting.",["7"])
row(250,"These results have been confirmed by two independent studies.8,9",["8,9"])
row(216,"An absorption peak appeared at 1,033 cm%1, confirming the assignment.",["%1"])
row(175,"The comparison involves 23 films and 8 reference samples.")
row(122,". REFERENCES")
row(102,"(1) An example of a bibliography entry which should stay in English.")
doc.endPDFPage()
doc.closePDF()
