import AppKit
import PDFKit

@main struct StructureTests {
    static func main() {
        let fig=LegendPlan("Fig. 1 | A comparison. a, Solar cells. b, Performance.")!
        precondition(fig.parts.count==2)
        let a=fig.parts[0].0,b=fig.parts[1].0
        precondition(fig.restore("比较。\(a)电池。\(b)性能。")=="图 1 | 比较。a，电池。b，性能。")
        precondition(fig.restore("比较。\(a)电池。")==nil && fig.restore("\(b)电池。\(a)性能。")==nil)
        precondition(fig.restore("\(a) \(b)性能。")==nil && fig.restore("\(a)电池。\(b)")==nil)
        print("Figure panel identification and rejection of incomplete responses OK")
    }
}
