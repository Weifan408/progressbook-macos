import AppKit
import CoreText

enum ReportPDF {
    static func render(_ text:String) throws -> Data {
        let data = NSMutableData()
        var page = CGRect(x:0,y:0,width:595,height:842)
        guard let sink = CGDataConsumer(data:data as CFMutableData),
              let context = CGContext(consumer:sink,mediaBox:&page,nil) else { throw CocoaError(.fileWriteUnknown) }
        let body = NSMutableAttributedString(string:"")
        for line in text.components(separatedBy:"\n") {
            let level = line.hasPrefix("# ") ? 1 : line.hasPrefix("## ") ? 2 : 0
            let display = level > 0 ? String(line.dropFirst(level+1)) : line.hasPrefix("- ") ? "•  " + line.dropFirst(2) : line
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 3
            style.paragraphSpacing = level == 0 ? 4 : 8
            style.lineBreakMode = .byWordWrapping
            let color = level == 2 ? NSColor(calibratedRed:0.09,green:0.33,blue:0.63,alpha:1) : NSColor.black
            let font = NSFont.systemFont(ofSize:level == 1 ? 22 : level == 2 ? 15 : 11.5,weight:level == 0 ? .regular : .semibold)
            body.append(NSAttributedString(string:display+"\n",attributes:[.font:font,.foregroundColor:color,.paragraphStyle:style]))
        }
        let setter = CTFramesetterCreateWithAttributedString(body)
        let path = CGPath(rect:CGRect(x:44,y:54,width:507,height:736),transform:nil)
        var index = 0, n = 1
        while index < body.length {
            let frame = CTFramesetterCreateFrame(setter,CFRange(location:index,length:0),path,nil)
            let count = CTFrameGetVisibleStringRange(frame).length
            guard count > 0 else { throw CocoaError(.fileWriteUnknown) }
            context.beginPDFPage(nil)
            context.textMatrix = .identity
            CTFrameDraw(frame,context)
            context.textPosition = CGPoint(x:44,y:28)
            let footer = NSAttributedString(string:tr("进度簿    /    \(n)", "ProgressBook    /    \(n)"),attributes:[.font:NSFont.systemFont(ofSize:10),.foregroundColor:NSColor.darkGray])
            CTLineDraw(CTLineCreateWithAttributedString(footer),context)
            context.endPDFPage()
            index += count; n += 1
        }
        context.closePDF()
        return data as Data
    }
}
