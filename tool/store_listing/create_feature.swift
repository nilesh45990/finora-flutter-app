import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
let w = 1024, h = 500
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: alpha)
}
func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
    CGRect(x:x, y:CGFloat(h)-y-height, width:width, height:height)
}
func label(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight, _ tint: UInt32) {
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize:size, weight:weight), .foregroundColor: NSColor(cgColor:color(tint))!]
    let text = NSAttributedString(string:value, attributes:attrs)
    text.draw(at: CGPoint(x:x,y:CGFloat(h)-y-text.size().height))
}
func load(_ path: String) -> CGImage {
    CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath:path) as CFURL,nil)!,0,nil)!
}
let gradient = CGGradient(colorsSpace:colorSpace, colors:[color(0xE8F5FF),color(0xA9D8F3),color(0x77B8E3)] as CFArray, locations:[0,0.64,1])!
ctx.drawLinearGradient(gradient,start:CGPoint(x:0,y:500),end:CGPoint(x:1024,y:0),options:[])
ctx.saveGState()
for radius in stride(from:CGFloat(245), through:420, by:35) {
    ctx.setStrokeColor(color(0xFFFFFF,0.28))
    ctx.setLineWidth(1.5)
    ctx.strokeEllipse(in:CGRect(x:850-radius,y:390-radius,width:radius*2,height:radius*2))
}
ctx.restoreGState()
let icon = load("store_listing/05-app-icon.png")
ctx.saveGState()
let iconRect = rect(50,52,48,48)
ctx.addPath(CGPath(roundedRect:iconRect,cornerWidth:11,cornerHeight:11,transform:nil))
ctx.clip()
ctx.draw(icon,in:iconRect)
ctx.restoreGState()
label("HisabNiti",110,57,30,.bold,0x07558F)
label("Your money,",48,133,56,.bold,0x123653)
label("at a glance.",48,193,56,.bold,0x123653)
label("Track expenses, plan budgets",51,282,24,.medium,0x245573)
label("and build savings goals.",51,314,24,.medium,0x245573)
// Small decorative accent using the brand green.
ctx.setFillColor(color(0x25C991))
ctx.addPath(CGPath(roundedRect:rect(51,376,74,5),cornerWidth:2.5,cornerHeight:2.5,transform:nil))
ctx.fillPath()
// Reuse the dashboard render from the store screenshot inside the device frame.
let screenshot = load("store_listing/01-overview.png")
let ui = screenshot.cropping(to:CGRect(x:107,y:400,width:866,height:1400))!
let frame = rect(635,38,328,530)
ctx.saveGState()
ctx.setShadow(offset:CGSize(width:0,height:-8),blur:18,color:color(0x123653,0.28))
ctx.setFillColor(color(0x123653))
ctx.addPath(CGPath(roundedRect:frame,cornerWidth:29,cornerHeight:29,transform:nil))
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
let screen = rect(642,45,314,516)
ctx.addPath(CGPath(roundedRect:screen,cornerWidth:22,cornerHeight:22,transform:nil))
ctx.clip()
ctx.draw(ui,in:screen)
ctx.restoreGState()
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath:"store_listing/feature-graphic.png") as CFURL,UTType.png.identifier as CFString,1,nil)!
CGImageDestinationAddImage(dest,ctx.makeImage()!,nil)
guard CGImageDestinationFinalize(dest) else { fatalError("PNG encoding failed") }
