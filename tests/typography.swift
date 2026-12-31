import Foundation
import AppKit
import CoreText
import PDFKit

let url=URL(fileURLWithPath:CommandLine.arguments[1])
var box=CGRect(x:0,y:0,width:336,height:392)
let doc=CGContext(url as CFURL,mediaBox:&box,nil)!
var stacked=false
func row(_ y:CGFloat, _ s:String, _ sz:CGFloat=10, bold:Bool=false, x:CGFloat=24, gray:CGFloat=0) {
    let a=NSMutableAttributedString(string:s,attributes:[.font:NSFont(name:bold ? "Helvetica-Bold":"TimesNewRomanPSMT",size:sz)!, .foregroundColor:NSColor(white:gray,alpha:1)])
    let reg=try! NSRegularExpression(pattern:"γ([sl])([DP])")
    for m in reg.matches(in:s,range:NSRange(location:0,length:a.length)) {
        if stacked {a.addAttribute(.kern,value:-2.5,range:m.range(at:1))}
        for i in 1...2 {
            a.addAttributes([.font:NSFont(name:"TimesNewRomanPSMT",size:sz*0.7)!, .baselineOffset: i==1 ? -3 : 5],range:m.range(at:i))
        }
    }
    doc.textPosition=CGPoint(x:x,y:y)
    CTLineDraw(CTLineCreateWithAttributedString(a),doc)
}
for i in 0...1 {
    stacked=i==1
    doc.beginPDFPage(nil)
    row(356,"Surface energy measurements",15,bold:true)
    row(331,"Contact angles were measured with two liquids using the same")
    row(317,"instrument. The surface energy was determined as described below.")
    row(289,"where γsD and γsP are the dispersion and polar components of the")
    row(275,"total surface energy of the solid. The liquid has components γlD")
    row(261,"and γlP. These values are known for both test liquids.")
    row(233,"To solve for γsD and γsP, contact angles from two testing liquids")
    row(219,"are required:")
    row(188,"γs = γsD + γsP",11,x:135)
    row(153,"Finally, the total surface energy of the solid is obtained by summing")
    row(139,"the dispersion and polar components: γs = γsD + γsP.")
    row(107,"Molecular dynamics simulations",12.5,bold:true)
    row(90,"The simulations were conducted with the software package.")
    row(76,"All simulated samples were then processed in a second step.")
    row(53,"Table 1. Results",9)
    if i==0 {
        row(12,"Content courtesy of Springer Nature, terms of use apply. Rights reserved",9,gray:0.45)
    } else {
        row(20,"Content provided by Springer Nature,",8,gray:0.45)
        row(10,"terms of use apply. All rights reserved.",8,gray:0.45)
    }
    doc.endPDFPage()
}
doc.closePDF()
