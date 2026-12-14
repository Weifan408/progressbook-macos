import AppKit

let target = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: target,withIntermediateDirectories: true)
for base in [16,32,128,256,512] {
    for factor in [1,2] {
        let size = base * factor
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size,pixelsHigh: size,bitsPerSample: 8,
                                  samplesPerPixel: 4,hasAlpha: true,isPlanar: false,colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0,bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = context
        let scale = CGFloat(size)/1024
        context.cgContext.scaleBy(x: scale,y: scale)
        let tile = NSBezierPath(roundedRect: NSRect(x: 102,y: 102,width: 820,height: 820),xRadius: 190,yRadius: 190)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0,height: -13*scale)
        shadow.shadowBlurRadius = 24*scale
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.26)
        shadow.set()
        NSColor.systemBlue.setFill(); tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(srgbRed: 0.24,green: 0.69,blue: 1,alpha: 1),
                   ending: NSColor(srgbRed: 0.08,green: 0.25,blue: 0.89,alpha: 1))!.draw(in: tile,angle: -75)
        func line(_ path: NSBezierPath,_ width: CGFloat,_ alpha: CGFloat = 1) {
            path.lineWidth = width
            path.lineCapStyle = .round; path.lineJoinStyle = .round
            NSColor.white.withAlphaComponent(alpha).setStroke(); path.stroke()
        }
        line(NSBezierPath(ovalIn: NSRect(x: 235,y: 235,width: 554,height: 554)),77,0.28)
        let arc = NSBezierPath()
        arc.appendArc(withCenter: NSPoint(x: 512,y: 512),radius: 277,startAngle: 90,endAngle: 8,clockwise: false)
        line(arc,77)
        let check = NSBezierPath()
        check.move(to: NSPoint(x: 386,y: 523))
        check.line(to: NSPoint(x: 484,y: 423))
        check.line(to: NSPoint(x: 747,y: 698))
        line(check,78)
        NSGraphicsContext.current = nil
        let name = "icon_\(base)x\(base)" + (factor == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png,properties: [:])!.write(to: target.appendingPathComponent(name))
    }
}

func chunk(_ type: String, _ payload: Data) -> Data {
    var length = UInt32(payload.count + 8).bigEndian
    return Data(type.utf8) + withUnsafeBytes(of: &length) { Data($0) } + payload
}
var icons = Data()
for (name, type) in [("16x16","icp4"),("16x16@2x","ic11"),("32x32","icp5"),("32x32@2x","ic12"),
                     ("128x128","ic07"),("128x128@2x","ic13"),("256x256","ic08"),("256x256@2x","ic14"),
                     ("512x512","ic09"),("512x512@2x","ic10")] {
    icons += chunk(type, try Data(contentsOf: target.appendingPathComponent("icon_\(name).png")))
}
try chunk("icns", icons).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
