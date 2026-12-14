// Crivo 06 fallback raster catalog: same paths and gradient as the approved SVG.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let folder = URL(fileURLWithPath: "Assets/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let gradient = CGGradient(colorsSpace: space, colors: [
    CGColor(srgbRed: 168.0/255, green: 209.0/255, blue: 1, alpha: 1),
    CGColor(srgbRed: 61.0/255, green: 99.0/255, blue: 166.0/255, alpha: 1)
] as CFArray, locations: [0, 1])!
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
let ring = CGMutablePath()
ring.move(to: p(42,171))
ring.addCurve(to: p(29,120), control1: p(32,155), control2: p(29,139))
ring.addLine(to: p(29,83))
ring.addCurve(to: p(80,32), control1: p(29,53), control2: p(50,32))
ring.addLine(to: p(176,32))
ring.addCurve(to: p(227,83), control1: p(206,32), control2: p(227,53))
ring.addLine(to: p(227,160))
ring.addCurve(to: p(176,211), control1: p(227,190), control2: p(206,211))
ring.addLine(to: p(64,211))
let bars = CGMutablePath()
for (x,y,w,h,r) in [(69,143,29,29,10),(108,105,40,67,13),(158,143,29,29,10)] {
    bars.addRoundedRect(in: CGRect(x:x,y:y,width:w,height:h), cornerWidth:CGFloat(r), cornerHeight:CGFloat(r))
}
let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("Contents.json"))) as! [String: Any]
let entries = catalog["images"] as! [[String: String]]
for entry in entries {
    guard let filename = entry["filename"], let size = entry["size"], let scale = entry["scale"],
          let points = Int(size.split(separator:"x")[0]), let multiplier = Int(scale.dropLast()) else { fatalError("Invalid icon catalog") }
    let pixels = points * multiplier
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(pixels))
    ctx.scaleBy(x: CGFloat(pixels)/1024, y: -CGFloat(pixels)/1024)
    ctx.translateBy(x: 122.88, y: 122.88); ctx.scaleBy(x: 3.04, y: 3.04)
    ctx.addPath(ring.copy(strokingWithWidth: 30.72, lineCap: .round, lineJoin: .round, miterLimit: 10))
    ctx.addPath(bars)
    ctx.clip()
    ctx.drawLinearGradient(gradient, start: .zero, end: p(256,256), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
    let dest = CGImageDestinationCreateWithURL(folder.appendingPathComponent(filename) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("Dock icon export failed") }
}
