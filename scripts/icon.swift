import AppKit

let keys = ["icp4","ic11","icp5","ic12","ic07","ic13","ic08","ic14","ic09","ic10"]
var chunks = Data()
func block(_ key: String, _ data: Data) -> Data {
    var length = UInt32(data.count + 8).bigEndian
    return Data(key.utf8) + Data(bytes:&length,count:4) + data
}
var index = 0
for side in [16,32,128,256,512] {
    for factor in 1...2 {
        let pixels = side * factor
        let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:image)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(pixels)/100,y:CGFloat(pixels)/100)
        let tile = NSBezierPath(roundedRect:NSRect(x:6,y:6,width:88,height:88),xRadius:20,yRadius:20)
        NSGradient(starting:NSColor(srgbRed:0.03,green:0.27,blue:0.44,alpha:1),
                   ending:NSColor(srgbRed:0.12,green:0.79,blue:0.69,alpha:1))!.draw(in:tile,angle:70)
        let bird = NSBezierPath()
        bird.move(to:NSPoint(x:18,y:24))
        bird.line(to:NSPoint(x:34,y:42))
        bird.curve(to:NSPoint(x:20,y:70),controlPoint1:NSPoint(x:24,y:47),controlPoint2:NSPoint(x:20,y:58))
        bird.curve(to:NSPoint(x:51,y:56),controlPoint1:NSPoint(x:29,y:60),controlPoint2:NSPoint(x:42,y:59))
        bird.curve(to:NSPoint(x:76,y:65),controlPoint1:NSPoint(x:52,y:74),controlPoint2:NSPoint(x:67,y:78))
        bird.line(to:NSPoint(x:85,y:61))
        bird.line(to:NSPoint(x:75,y:57))
        bird.curve(to:NSPoint(x:36,y:32),controlPoint1:NSPoint(x:72,y:37),controlPoint2:NSPoint(x:55,y:29))
        bird.close()
        NSColor.white.setFill()
        bird.fill()
        NSColor(srgbRed:0.02,green:0.28,blue:0.34,alpha:1).setFill()
        NSBezierPath(ovalIn:NSRect(x:63,y:62,width:4.5,height:4.5)).fill()
        NSGraphicsContext.current = nil
        chunks += block(keys[index],image.representation(using:.png,properties:[:])!)
        index += 1
    }
}
try block("icns",chunks).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
