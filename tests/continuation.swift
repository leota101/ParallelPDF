import AppKit
import CoreText
import PDFKit
var box=CGRect(x:0,y:0,width:360,height:430)
let doc=CGContext(URL(fileURLWithPath:CommandLine.arguments[1]) as CFURL,mediaBox:&box,nil)!
func row(_ y:CGFloat,_ s:String,lead:String="") {
    let attr=NSMutableAttributedString(string:s,attributes:[.font:NSFont(name:"TimesNewRomanPSMT",size:10)!])
    if !lead.isEmpty {
        attr.addAttribute(.font,value:NSFont(name:"Helvetica-Bold",size:10)!,range:NSRange(location:0,length:lead.utf16.count))
    }
    for (key,shift) in [("−1",3.8),("1H",4),("13C",4),("4N",-2.4),("6)",-2.4)] {
        let re=try! NSRegularExpression(pattern:NSRegularExpression.escapedPattern(for:key))
        for m in re.matches(in:s,range:NSRange(location:0,length:attr.length)) {
            attr.addAttributes([.font:NSFont(name:"TimesNewRomanPSMT",size:7)!, .baselineOffset:shift],range:NSRange(location:m.range.location,length:key=="−1" || key=="13C" ? 2:1))
        }
    }
    doc.textPosition=CGPoint(x:24,y:y)
    CTLineDraw(CTLineCreateWithAttributedString(attr),doc)
}
doc.beginPDFPage(nil)
row(394,"Published online: 19 June 2026")
row(356,"Material characterization. 1H NMR spectra and 13C NMR were recorded",lead:"Material characterization.")
row(342,"on Bruker AVANCE 400 MHz spectrometer at room temperature. A peak")
row(328,"was observed at 1,033 cm−1 in the spectra of the samples.")
row(292,"DFT calculation. The molecular DFT calculations were performed",lead:"DFT calculation.")
row(278,"using Gaussian software and the B3LYP functional.")
row(240,"SFG measurement. The measurements were performed on a full device.",lead:"SFG measurement.")
row(226,"The flow rate was kept at 100 ml min−1 in a solution of (Bu4NPF6).")
row(61,"As is well known, the packing of interlayer molecules fundamentally")
row(47,"affects the surface properties of the active layer. With a more")
row(13,"Content courtesy of Springer Nature, terms of use apply. Rights reserved")
doc.endPDFPage()
doc.beginPDFPage(nil)
row(389,"perpendicular orientation of the PDI core, we are interested to know")
row(375,"how the effect of this orientation influences the interfacial dipole.")
row(332,"An isolated peak was observed at 1,033 cm−1.")
row(291,"Charge response. The surface energy was measured at room temperature.",lead:"Charge response.")
row(256,"The original equation is given by \\(\\gamma_{s}^{D}\\) in the text.")
doc.endPDFPage()
doc.closePDF()
